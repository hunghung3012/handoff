# services/assistant (Python): trợ lý AI gợi ý vật liệu (C5)

Chạy: `uv run uvicorn assistant.main:app --port 8003` (`scripts/dev.ps1` tự bật, nạp key của nhà cung cấp từ
`.secrets/local.env`). Test: `uv run pytest` (não giả, không gọi mạng); `uv run pytest -m live -s` gọi LLM thật.

## Vì sao tách service
LLM chậm (vài giây đến vài chục giây/lượt), có quota, đổi nhà cung cấp được. Gateway giữ hội thoại + quyền; estimator
giữ catalog + tiền; assistant **không lưu gì**, nhận bối cảnh mỗi lượt ([ADR-0010](../04-decisions/0010-llm-provider-and-prompts.md)).

## Thay "não" (nhà cung cấp LLM)
- `src/assistant/llm/base.py`: `LLMProvider.generate(system, messages, tools, require_tool)` → `Completion(text, tool_calls)`.
  Kiểu tin nhắn / công cụ trung lập (`Message`, `ToolSpec`, `ToolCall`, `ImagePart`).
- `llm/gemini.py`: Gemini REST `generateContent` + function calling (`toolConfig.mode = ANY`), gửi lại nguyên văn
  `content` của model (Gemini 3 cần `thoughtSignature`), thử lại 429/500/503 (2 s, 4 s).
- `llm/openai_compat.py` (mặc định, [ADR-0016](../04-decisions/0016-llm-gateway-openai-compatible.md)): `OpenAICompatProvider`,
  REST `POST {base}/chat/completions` cho mọi cổng kiểu OpenAI (cổng vibi.top = cấu hình `gateway`). Luôn
  `tool_choice=auto` (cổng làm hỏng `required` / chỉ định tên); `require_tool` giữ bằng 1 lần nhắc "gọi đúng 1 công cụ",
  vẫn chữ thì trả chữ (agent coi là lời nhắn). Gửi lại nguyên văn message của model (giữ `reasoning_content` khi bật
  suy nghĩ). Thử lại 429/500/502/503/504/524 (2 s, 4 s); không ghi key vào lỗi / log.
- `llm/schema.py`: `clean_schema` bỏ khoá `$…` khỏi JSON Schema (dùng chung).
- `llm/fake.py`: não giả cho test. Thêm nhà cung cấp: 1 lớp con + 1 nhánh `llm/factory.py`, chọn bằng `LLM_PROVIDER`.

| Biến | Ý nghĩa |
|---|---|
| `LLM_PROVIDER` | `gateway` (mặc định) \| `gemini` (dự phòng) \| `fake` (test) |
| `LLM_MODEL` | `deepseek-v4.1-flash` (mặc định) \| `claude-haiku-5-5` \| `gpt-6-luna`; Gemini: `gemini-3.5-flash-lite`. Ghim phiên bản |
| `LLM_GATEWAY_API_KEY`, `LLM_GATEWAY_BASE_URL` | key + base URL của cổng, chỉ ở `.secrets/local.env` |
| `LLM_GATEWAY_MODELS` | các model key cho phép; `LLM_MODEL` không có trong đây → lỗi ngay khi tạo provider |
| `LLM_REASONING_EFFORT` | `none` (mặc định, nhanh) \| `low` \| `high` \| `max` |
| `LLM_THINKING` | chỉ Gemini (`low`) |

Đổi model: sửa 1 dòng `LLM_MODEL` trong `services/assistant/.env`. Quay lại Gemini: `LLM_PROVIDER=gemini` +
`LLM_MODEL=gemini-3.5-flash-lite`. `/health` trả `provider`, `model`, `configured` (gateway: có key **và** base URL;
gemini: có key; fake: luôn đúng).

## Prompt (dữ liệu, không nằm trong code): `prompts/`
| File | Nội dung |
|---|---|
| `manifest.json` | tên + **version** (semver; đổi prompt thì tăng; hiện `1.5.0`), thứ tự ghép system prompt, chế độ, schema |
| `system.md` | vai trò, 7 luật (chỉ sản phẩm có trong catalog, không ra số tiền, đúng khu vực / công việc, hỏi kỹ tối đa 4 câu / 3–6 lựa chọn, có `multi: true`, trả bằng `reply`) |
| `workflow.md` | giai đoạn `gather` (tin đầu tóm tắt phòng + số đo + tình trạng → hỏi kỹ 2–3 lượt đủ danh sách cần biết / xử lý hiện trạng → tóm tắt yêu cầu + `confirm_brief`) → `propose` → `review` → `offer_image` → `done` |
| `catalog_rules.md` | cách dùng `catalog_shortlist`, `selectable`, `verified`, phân khúc theo `group_price` |
| `glossary.md` | kiến thức vật liệu VN (ceramic / porcelain, men bóng / mờ, kích thước, sơn, bả, thạch cao) |
| `examples.md` | ví dụ hội thoại (tin đầu tóm tắt phòng + hỏi kỹ `multi`, trả lời một phần hỏi tiếp, `confirm_brief` trước khi gợi ý, sửa danh sách, xác nhận) |
| `modes/*.md` | chế độ: theo yêu cầu, người dùng nêu vật liệu, gửi ảnh, chỉnh danh sách |
| `reply.schema.json` | tham số công cụ `reply`: stage, message, questions[{id,text,options,multi}] (tối đa 4 câu, 3–6 lựa chọn), items[], observations |
Mỗi câu trả lời ghi `prompt_version` + `model` (gateway lưu vào tin nhắn) để truy lại.

## Một lượt (`agent.py`)
1. Bối cảnh: dự án (khu vực + diện tích + D×R, công việc + tài nguyên), giai đoạn, danh sách hiện tại, và
   `catalog_shortlist` = tối đa 15 sản phẩm chọn được cho **mọi tài nguyên có nhóm vật liệu** (đọc sẵn → ít vòng gọi).
2. Vòng công cụ (tối đa `MAX_TOOL_STEPS` = 8): `search_materials`, `list_material_categories`, `get_material`, `reply`.
   Vòng cuối chỉ còn `reply`. Model nói "đã gợi ý" mà thiếu `items` → nhắc lại 1 lần.
3. Kiểm từng dòng: khu vực có trong dự án, công việc có, tài nguyên thuộc công việc, `material_id` có trong catalog,
   đúng `resource_id`, chọn được. Sai → bỏ, ghi `dropped`. Dòng thợ tự sửa (`edited_by_user`) luôn giữ.
4. Ảnh người dùng gửi: tải URL ký (≤ 10 MB) → gửi model dạng ảnh; model ghi `observations` (ước lượng).

## API
- `GET /health` → `{provider, model, prompts, configured}`
- `POST /chat` `{context, history[], text?, image?{url|b64}, event?, stage, proposal[]}` →
  `{stage, message, questions[{id, text, options, multi}], proposal|null, observations, dropped[], prompt_version, model, tool_calls}`.
  `agent.py` `_finish()` giữ tối đa 4 câu hỏi, mỗi câu tối đa 6 lựa chọn (`Question.multi` mặc định `false`).
  `422` ảnh hỏng; `503` LLM / catalog lỗi (có lý do, vd. hết quota).
  `context.rooms[].condition` (B6, có khi thợ đã xác nhận tình trạng khu vực): `{confirmed_at, photos, defects[{label,
  name, photos, regions, max_confidence}]}`, chỉ lỗi thợ giữ tick. Prompt 1.5.0 (`workflow.md`, mục `gather` + Tình trạng khu vực):
  tin đầu tóm tắt phòng + số đo + tình trạng, hỏi kỹ cả hướng xử lý hiện trạng (chỉ dùng công việc có trong `works`, việc ngoài catalog chỉ nhắc), chốt qua `confirm_brief` trước khi gợi ý.
- `POST /material-import/chat` (C6, [ADR-0013](../04-decisions/0013-ai-material-import-mapping.md)) `{document, history[], text?, event?, mappings[], patches[], excluded[], preview[]}` →
  `{message, questions[], mappings[], patches[], excluded[], ready, dropped[], prompt_version, model}`. Bộ prompt riêng
  `prompts/material_import/` (manifest version riêng, 1.3.1). AI không trả bảng, không tự ra giá. Lượt nào cũng phải có
  `mappings` (đoán tốt nhất, câu hỏi đi kèm): reply thiếu → nhắc lại 1 lần; vẫn không có mappings → `ready` = false.
- `POST /chat/stream` (C5, [ADR-0017](../04-decisions/0017-assistant-streaming-over-ws.md)): cùng body như `/chat`,
  trả **NDJSON** (`application/x-ndjson`, 1 dòng JSON / sự kiện, `X-Accel-Buffering: no`):
  `{"type":"status","key","text","state":"running"|"done","detail"?}` (bước: đọc yêu cầu, xem ảnh, tra từng nhóm vật
  liệu theo tên nhóm trong catalog + số mẫu), `{"type":"thinking","delta"}` (gom ≤ 1 lần / 150 ms),
  `{"type":"text","delta"}` (lời nhắn `reply` đọc từ JSON dở dang, không lặp qua các vòng), `{"type":"pending","block":
  "materials"|"inquiry","text"}` (khối tổng thể sắp có, mỗi khối 1 lần), dòng cuối `{"type":"final","response":
  ChatResponse}` hoặc `{"type":"error","status":422|503|500,"message"}` (cùng nội dung `detail` như `/chat`).
  Provider không stream (Gemini, giả) vẫn chạy: chỉ có `status` / `pending` rồi `final`.
- `POST /material-import/chat/stream` (C6): như `/material-import/chat`, NDJSON cùng kiểu sự kiện; bước "Đang đọc
  file", tra giá (công cụ), `pending: import_table` ngay đầu lượt khi file có bảng (lượt nào cũng ghép cột), lời nhắn
  chạy dần từ `message` của `reply`.
- `POST /images/generate` `{context, proposal[], material_names}` → `{image_b64, generator, placeholder, caption}`.
  Interface `ImageGenerator`; **tạm** `PlaceholderImageGenerator` (ảnh tổng hợp liệt kê vật liệu) để thử luồng gửi ảnh
  (hung chốt 2026-12-16). Sau: retexture C3 / AI sinh ảnh, cùng interface.

## Đo thực tế (2026-12-16, catalog Hà Nội Q3/2026)
- `gemini-3.5-flash`: lượt hỏi ~30 s, lượt gợi ý 60–150 s (giờ cao điểm). Key free tier: **20 request/ngày** cho
  model này (mỗi lượt 1–4 request) → hết trong buổi thử, báo `503` "hết quota".
- `gemini-3.5-flash-lite`: lượt gợi ý ~8–10 s, gợi ý đủ lót + phủ + bả + trần, quota free cao hơn.
- Catalog chưa có gạch vân gỗ → prompt bắt AI nói thẳng thay vì chọn bừa.

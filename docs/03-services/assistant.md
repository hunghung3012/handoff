# services/assistant (Python): trợ lý AI gợi ý và nhập vật liệu (C5, C6)

Chạy: `uv run uvicorn assistant.main:app --port 8003` (`scripts/dev.ps1` tự bật, nạp key của nhà cung cấp từ
`.secrets/local.env`). Test: `uv run pytest` (não giả, không gọi mạng); `uv run pytest -m live -s` gọi LLM thật.

## Vì sao tách service
Gateway giữ hội thoại và quyền truy cập. Estimator giữ catalog và tính tiền. Assistant nhận bối cảnh mỗi lượt
và gọi nhà cung cấp qua [interface chung](../04-decisions/0010-llm-provider-and-prompts.md). Khi chọn Codex,
CLI lưu thread của lượt chat trong lịch sử Codex trên máy dev.

## Thay "não" (nhà cung cấp LLM)
- `src/assistant/llm/base.py` định nghĩa `generate` và `generate_stream`. Cả hai trả `Completion` gồm nội dung,
  lời gọi công cụ và thông tin nhà cung cấp. C5 và C6 ghi `model` theo phản hồi cuối (`reply` hoặc chữ thường),
  ví dụ `codex:gpt-6.3-astra` hoặc `gateway:deepseek-v4.1-flash`. Nếu thiếu thông tin, agent dùng tên và model
  đã cấu hình của provider.
- `llm/codex_app_server.py` ([ADR-0018](../04-decisions/0018-codex-cli-provider.md)) dùng phiên ChatGPT của
  Codex CLI trên máy dev. Một tiến trình `codex app-server` xử lý tuần tự. Các vòng tra cứu cùng lượt dùng lại
  thread còn sống. `outputSchema` giới hạn tên công cụ, service kiểm tra `args_json` rồi gọi công cụ.
  Khi stream, `ReplyWatcher` đọc dần tham số của `reply` để hiện lời nhắn và khung chờ. JSON thô không gửi ra app.
- `llm/fallback.py` chuyển sang gateway nếu Codex báo `LLMError`, kể cả thiếu CLI, chưa đăng nhập, hết hạn mức
  hoặc quá giờ. Gateway nhận cùng lịch sử. Khi `Message.raw_provider` khác tên provider đích, provider dựng lại
  tin từ chữ và lời gọi công cụ. Các vòng còn lại của lượt tiếp tục qua gateway. Lượt mới thử lại Codex.
  Nếu cả hai lỗi, service trả lỗi gateway kèm lý do Codex thất bại.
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
| `LLM_PROVIDER` | `gateway` (mặc định trong file mẫu) \| `codex` (máy dev đã đăng nhập) \| `gemini` \| `fake` (test) |
| `LLM_MODEL` | Model khi chọn gateway hoặc Gemini. Gateway mặc định dùng `deepseek-v4.1-flash`, có thể chọn `gpt-6-luna`. |
| `CODEX_BIN` | Tên lệnh `codex` trong PATH hoặc đường dẫn đầy đủ đến CLI |
| `CODEX_MODEL` | Model chính khi chọn Codex, mặc định `gpt-6.3-astra` |
| `CODEX_REASONING_EFFORT` | `low` (mặc định) \| `medium` \| `high` |
| `CODEX_TURN_TIMEOUT_S` | Mặc định 120 giây cho mỗi lần gọi Codex. Một lượt chat có thể gọi nhiều lần. |
| `LLM_FALLBACK_PROVIDER` | Chỉ áp dụng khi chọn Codex. `gateway` (mặc định) tự chuyển khi lỗi, `none` tắt dự phòng. |
| `LLM_FALLBACK_MODEL` | Model dự phòng của gateway, mặc định `deepseek-v4.1-flash`, độc lập với `LLM_MODEL` |
| `LLM_GATEWAY_API_KEY`, `LLM_GATEWAY_BASE_URL` | key + base URL của cổng, chỉ ở `.secrets/local.env` |
| `LLM_GATEWAY_MODELS` | Danh sách model được phép qua cổng. Factory kiểm tra `LLM_MODEL` khi dùng gateway chính hoặc `LLM_FALLBACK_MODEL` khi dùng gateway dự phòng. |
| `LLM_REASONING_EFFORT` | Chỉ gateway. `none` (mặc định, nhanh) \| `low` \| `high` \| `max` |
| `LLM_THINKING` | chỉ Gemini (`low`) |

### Đổi nhà cung cấp

Sau khi [cài CLI và đăng nhập](../setup/local-environment.md#codex-cli-trên-máy-dev), giữ nguyên các biến model
và cấu hình cổng. Trong `services/assistant/.env`, chỉ đổi dòng `LLM_PROVIDER=gateway` thành `LLM_PROVIDER=codex`
hoặc ngược lại, rồi khởi động lại assistant. Nếu chọn Gemini, đặt `LLM_PROVIDER=gemini`,
`LLM_MODEL=gemini-3.5-flash-lite` và cấu hình `GEMINI_API_KEY`.

### Kiểm tra bằng `GET /health`

Ví dụ khi bật Codex và dự phòng qua gateway, máy tìm thấy CLI.

```json
{
  "status": "ok",
  "service": "assistant",
  "provider": "codex",
  "model": "gpt-6.3-astra",
  "prompts": "material-advisor/1.5.0",
  "import_prompts": "material-import/1.3.1",
  "configured": true,
  "fallback": {"provider": "gateway", "model": "deepseek-v4.1-flash"},
  "codex": {"found": true, "model": "gpt-6.3-astra", "effort": "low"}
}
```

- `provider` và `model` mô tả cấu hình chính. Xem `model` trong phản hồi chat để biết bên thực sự trả lời.
  `fallback` là `null` nếu không bật dự phòng. Chỉ có trường `codex` khi `LLM_PROVIDER=codex`.
- `codex.found` cho biết `shutil.which` tìm thấy CLI. Endpoint không chạy Codex, kiểm tra đăng nhập hay gọi model.
  Với Codex, `configured=true` khi tìm thấy CLI **hoặc** đã bật gateway dự phòng và có đủ key cùng URL.
  Với gateway, cần cả key và URL. Gemini cần key. Provider giả luôn trả `true`.
- **Lưu ý khi bật dự phòng**. Factory tạo gateway ngay khi khởi tạo provider. Nếu tìm thấy CLI nhưng thiếu
  key hoặc URL của cổng, `configured` vẫn có thể là `true` trong khi chat báo lỗi cấu hình. Điền đủ hai biến
  trong `.secrets/local.env` hoặc đặt `LLM_FALLBACK_PROVIDER=none` để chỉ dùng Codex.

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
- `GET /health` trả cấu hình chính, dự phòng và phiên bản prompt như ví dụ ở trên.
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

# services/assistant (Python): trợ lý AI gợi ý và nhập vật liệu (C5, C6)

Chạy: `uv run uvicorn assistant.main:app --port 8003` (`scripts/dev.ps1` tự bật, nạp key của nhà cung cấp từ
`.secrets/local.env`). Test: `uv run pytest` (não giả, không gọi mạng); `uv run pytest -m live -s` gọi LLM thật.

## Vì sao tách service
Gateway giữ hội thoại và quyền truy cập. Estimator giữ catalog và tính tiền. Assistant nhận bối cảnh mỗi lượt
và gọi nhà cung cấp qua [interface chung](../04-decisions/0010-llm-provider-and-prompts.md). Khi chọn Codex,
CLI lưu thread của lượt chat trong lịch sử Codex trên máy dev.

## Thay "não" (nhà cung cấp LLM)

C5 và C6 dùng chung `llm/factory.py`. Trên máy hung, chọn **Cockpit → DeepSeek** theo
[ADR-0019](../04-decisions/0019-cockpit-and-ai-bridge.md). `gateway` ở đây là cổng LLM kiểu OpenAI,
khác với service Node.js mà Flutter gọi. Assistant chỉ dùng [ai-bridge](ai-bridge.md) khi chọn bằng tay.

- `src/assistant/llm/base.py` định nghĩa `generate` và `generate_stream`. Cả hai trả `Completion` gồm nội dung,
  lời gọi công cụ và thông tin nhà cung cấp. C5 và C6 ghi `model` theo phản hồi cuối (`reply` hoặc chữ thường),
  ví dụ `cockpit:gpt-6.3-astra`, `bridge:gpt-6.3-astra` hoặc `gateway:deepseek-v4.1-flash`. Nếu thiếu thông tin, agent dùng tên và model
  đã cấu hình của provider.
- `llm/codex_app_server.py` ([ADR-0018](../04-decisions/0018-codex-cli-provider.md)) dùng phiên ChatGPT của
  Codex CLI trên máy dev. Một tiến trình `codex app-server` xử lý tuần tự. Các vòng tra cứu cùng lượt dùng lại
  thread còn sống. `outputSchema` giới hạn tên công cụ, service kiểm tra `args_json` rồi gọi công cụ.
  Khi stream, `ReplyWatcher` đọc dần tham số của `reply` để hiện lời nhắn và khung chờ. JSON thô không gửi ra app.
- `llm/fallback.py` chuyển thẳng sang gateway khi Cockpit, bridge hoặc Codex báo `LLMError`, ví dụ hết
  hạn mức hoặc quá giờ. Gateway nhận cùng lịch sử. Khi `Message.raw_provider` khác tên provider đích,
  provider dựng lại tin từ chữ và lời gọi công cụ. Các vòng còn lại của lượt tiếp tục qua gateway.
  Lượt mới thử lại nguồn chính. Nếu cả hai lỗi, service trả lỗi gateway kèm lý do nguồn chính thất bại.
- `llm/gemini.py`: Gemini REST `generateContent` + function calling (`toolConfig.mode = ANY`), gửi lại nguyên văn
  `content` của model (Gemini 3 cần `thoughtSignature`), thử lại 429/500/503 (2 s, 4 s).
- `llm/openai_compat.py` dùng `OpenAICompatProvider` để gọi `POST {base}/chat/completions`.
  - Cockpit và bridge gửi `tool_choice=required` khi có công cụ và `require_tool` bật, bỏ vòng nhắc
    và không thử lại trước khi chuyển dự phòng. Assistant dùng `INTERNAL_KEY` làm Bearer token cho bridge.
  - Cổng `gateway` (vibi.top, [ADR-0016](../04-decisions/0016-llm-gateway-openai-compatible.md)) dùng
    `tool_choice=auto` vì cổng xử lý sai `required` và chỉ định tên. Nếu bắt buộc gọi công cụ mà model
    trả chữ, nhắc một lần rồi chấp nhận lời nhắn. Giữ `reasoning_content` khi gửi lại message của model.
    Thử lại 429/500/502/503/504/524 sau 2 s và 4 s.
- `llm/schema.py`: `clean_schema` bỏ khoá `$…` khỏi JSON Schema (dùng chung).
- `llm/fake.py`: não giả cho test. Thêm nhà cung cấp: 1 lớp con + 1 nhánh `llm/factory.py`, chọn bằng `LLM_PROVIDER`.

| Biến | Ý nghĩa |
|---|---|
| `LLM_PROVIDER` | `cockpit` (máy hung), `bridge` (bật tay), `gateway` (mặc định trong repo), `codex` (CLI trực tiếp), `gemini` hoặc `fake` (test) |
| `COCKPIT_API_KEY` | Khoá Cockpit trong `.secrets/local.env` |
| `COCKPIT_BASE_URL`, `COCKPIT_MODEL`, `COCKPIT_TIMEOUT_S` | Mặc định `http://localhost:63888/v1`, `gpt-6.3-astra`, 60 giây |
| `AI_BRIDGE_BASE_URL`, `AI_BRIDGE_MODEL` | Mặc định `http://localhost:8004/v1`, `gpt-6.3-astra`. Đặt cùng `INTERNAL_KEY` với bridge. |
| `LLM_TIMEOUT_S` | Mặc định 120 giây cho mỗi lần assistant gọi bridge, gateway hoặc Gemini. |
| `LLM_MODEL` | Model khi chọn gateway hoặc Gemini. Gateway mặc định dùng `deepseek-v4.1-flash`, có thể chọn `gpt-6-luna`. |
| `CODEX_BIN` | Tên lệnh `codex` trong PATH hoặc đường dẫn đầy đủ đến CLI |
| `CODEX_MODEL` | Model chính khi chọn Codex, mặc định `gpt-6.3-astra` |
| `CODEX_REASONING_EFFORT` | `low` (mặc định) \| `medium` \| `high` |
| `CODEX_TURN_TIMEOUT_S` | Mặc định 120 giây cho mỗi lần gọi Codex. Một lượt chat có thể gọi nhiều lần. |
| `LLM_FALLBACK_PROVIDER` | Áp dụng cho `cockpit`, `bridge` và `codex`. `gateway` (mặc định) tự chuyển khi lỗi, `none` tắt dự phòng. |
| `LLM_FALLBACK_MODEL` | Model dự phòng của gateway, mặc định `deepseek-v4.1-flash`, độc lập với `LLM_MODEL` |
| `LLM_GATEWAY_API_KEY`, `LLM_GATEWAY_BASE_URL` | key + base URL của cổng, chỉ ở `.secrets/local.env` |
| `LLM_GATEWAY_MODELS` | Danh sách model được phép qua cổng. Factory kiểm tra `LLM_MODEL` khi dùng gateway chính hoặc `LLM_FALLBACK_MODEL` khi dùng gateway dự phòng. |
| `LLM_REASONING_EFFORT` | Chỉ gateway. `none` (mặc định, nhanh) \| `low` \| `high` \| `max` |
| `LLM_THINKING` | chỉ Gemini (`low`) |

### Đổi nhà cung cấp

Theo [hướng dẫn máy dev](../setup/local-environment.md#trợ-lý-ai-c5-c6), đổi dòng `LLM_PROVIDER` trong
`services/assistant/.env` rồi khởi động lại assistant. Chọn `cockpit` khi Cockpit đang chạy, `bridge` khi đã
bật `./scripts/dev.ps1 -Bridge` hoặc `codex` để gọi CLI trực tiếp. Nếu chọn Gemini, đặt `LLM_PROVIDER=gemini`,
`LLM_MODEL=gemini-3.5-flash-lite` và cấu hình `GEMINI_API_KEY`.

### Kiểm tra bằng `GET /health`

Ví dụ khi bật Codex và dự phòng qua gateway, máy tìm thấy CLI.

```json
{
  "status": "ok",
  "service": "assistant",
  "provider": "codex",
  "model": "gpt-6.3-astra",
  "prompts": "material-advisor/1.6.0",
  "import_prompts": "material-import/1.7.0",
  "configured": true,
  "fallback": {"provider": "gateway", "model": "deepseek-v4.1-flash"},
  "codex": {"found": true, "model": "gpt-6.3-astra", "effort": "low"}
}
```

- `provider` cho biết nguồn chính đã chọn. Xem `model` trong phản hồi chat để biết bên thực sự trả lời.
  Với `cockpit` và `bridge`, `/health` hiện trả `model` theo `LLM_MODEL` và `fallback: null` kể cả khi bật
  dự phòng. `configured` kiểm tra khoá và URL của nguồn chính và của gateway nếu bật dự phòng,
  không thử kết nối. Chỉ `LLM_PROVIDER=codex` có trường `codex` và hiển thị được cấu hình `fallback`.
- `codex.found` cho biết `shutil.which` tìm thấy CLI. Endpoint không chạy Codex, kiểm tra đăng nhập hay gọi model.
  Với Codex, `configured=true` khi tìm thấy CLI **hoặc** đã bật gateway dự phòng và có đủ key cùng URL.
  Với gateway, cần cả key và URL. Gemini cần key. Provider giả luôn trả `true`.
- **Lưu ý khi bật dự phòng**. Factory tạo gateway ngay khi khởi tạo provider. Nếu tìm thấy CLI nhưng thiếu
  key hoặc URL của cổng, `configured` vẫn có thể là `true` trong khi chat báo lỗi cấu hình. Điền đủ hai biến
  trong `.secrets/local.env` hoặc đặt `LLM_FALLBACK_PROVIDER=none` để chỉ dùng Codex.

## Prompt (dữ liệu, không nằm trong code): `prompts/`
| File | Nội dung |
|---|---|
| `manifest.json` | tên, version, thứ tự ghép prompt, chế độ, schema, đường dẫn bộ phân loại và câu từ chối |
| `scope_check.md` | chỉ dẫn phân loại yêu cầu trước khi chạy agent |
| `system.md` | phạm vi, vai trò, luật chọn sản phẩm trong catalog, hỏi kỹ tối đa 4 câu / 3–6 lựa chọn, có `multi: true`, trả bằng `reply` |
| `workflow.md` | giai đoạn `gather` (tin đầu tóm tắt phòng + số đo + tình trạng → hỏi kỹ 2–3 lượt đủ danh sách cần biết / xử lý hiện trạng → tóm tắt yêu cầu + `confirm_brief`) → `propose` → `review` → `offer_image` → `done` |
| `catalog_rules.md` | cách dùng `catalog_shortlist`, `selectable`, `verified`, phân khúc theo `group_price` |
| `glossary.md` | kiến thức vật liệu VN (ceramic / porcelain, men bóng / mờ, kích thước, sơn, bả, thạch cao) |
| `examples.md` | ví dụ hội thoại (tin đầu tóm tắt phòng + hỏi kỹ `multi`, trả lời một phần hỏi tiếp, `confirm_brief` trước khi gợi ý, sửa danh sách, xác nhận) |
| `modes/*.md` | chế độ: theo yêu cầu, người dùng nêu vật liệu, gửi ảnh, chỉnh danh sách |
| `reply.schema.json` | tham số công cụ `reply` gồm scope, stage, message, questions[{id,text,options,multi}] (tối đa 4 câu, 3–6 lựa chọn), items[], observations |
Mỗi câu trả lời ghi `prompt_version` + `model` (gateway lưu vào tin nhắn) để truy lại.

## Kiểm phạm vi C5 và C6 [2b]

1. `scope_guard.scope_check` dùng provider hiện tại để phân loại tin mới, hai tin gần nhất đã rút gọn,
   sự kiện và cờ đính kèm. Bảng và ảnh chỉ gửi cho agent chính. Lượt ngắn dùng effort thấp, giới hạn 192 token
   với OpenAI-compatible và Gemini. Kết quả `{scope, reason}` chỉ dùng nội bộ. Nếu `out`, trả ngay câu từ chối
   trong manifest. Khi lỗi provider hoặc JSON không dùng được, tiếp tục sang lớp 2.
2. Chỉ nhận kết quả từ một `reply` có `scope="in"`. Với câu hỏi hỗn hợp, prompt yêu cầu chỉ xử lý phần hợp lệ.
   Nếu `out`, thiếu cờ, sai cờ hoặc model chỉ trả chữ, bỏ nội dung và giữ trạng thái trước lượt.
   C5 giữ stage, trả `proposal=null`. C6 giữ mappings, patches, excluded, trả `ready=false` và không mời tải file.

JSON và NDJSON dùng chung hai lớp. Lớp 1 từ chối trước khi phát tiến trình thì stream chỉ có `final`.
Sau lớp 1, trạng thái, khung chờ
và `thinking` phát trong lúc model xử lý. Nhãn tra cứu chỉ dùng tên nhóm lấy từ catalog.
Hai bộ prompt yêu cầu đặt `scope` đầu tiên. Khi `ReplyWatcher` đọc đủ `scope="in"`, `TurnEmitter` phát phần
`message` đã đọc và các mẩu chữ tiếp theo. Khi chưa xác định phạm vi hoặc gặp `out`, không phát `text`.
Nếu một trong hai lớp từ chối sau khi đã phát tiến trình, assistant gửi đúng một `blocked` ngay trước `final`.
`blocked.message` và `final.response.message` cùng là câu từ chối cố định của luồng đó.
`final` luôn quyết định nội dung hiển thị và lưu. Suy nghĩ và chữ tạm không được đưa vào lịch sử.
Test giả lập nằm ở `tests/test_scope_guard.py`. Chạy riêng các ca dùng model thật bằng
`uv run pytest -m live tests/test_scope_guard.py -q`.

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
  name, photos, regions, max_confidence}]}`, chỉ lỗi thợ giữ tick. Prompt 1.6.0 (`workflow.md`, mục `gather` + Tình trạng khu vực):
  tin đầu tóm tắt phòng + số đo + tình trạng, hỏi kỹ cả hướng xử lý hiện trạng (chỉ dùng công việc có trong `works`, việc ngoài catalog chỉ nhắc), chốt qua `confirm_brief` trước khi gợi ý.
- `POST /material-import/chat` (C6, [ADR-0013](../04-decisions/0013-ai-material-import-mapping.md)) `{document, new_files?, history[], text?, event?, mappings[], patches[], excluded[], preview[]}` →
  `{scope, message, questions[], mappings[], patches[], excluded[], ready, dropped[], prompt_version, model}`.
  `scope` là `in` hoặc `out`, kể cả khi lớp 1 chặn ngay và chỉ có `final` trên luồng NDJSON.
  Bộ prompt `prompts/material_import/` (version 1.6.0) dùng `new_files: [{file_id, file_name}]` trong thẻ
  `<import_data>` để xác nhận file mới một lần và đọc lại toàn bộ bảng. Mặc định danh sách rỗng.
  AI không trả bảng, không tự ra giá. Khi chưa có bảng, gửi
  `document: {}`. Trợ lý trả lời câu hỏi về vật liệu, kết bằng lời mời tải file, giữ `ready=false` và các danh sách
  ghép cột, sửa ô, bỏ dòng rỗng. Khi có bảng từ hai dòng và chưa có cách ghép cột, trợ lý nhắc model một lần nếu thiếu `mappings`.
  Mỗi bảng trong `document.sheets` có thể kèm `file_id`, `file_name`, `table_index` (từ 0 trong từng file) và
  `row_numbers` (số dòng gốc từ 1). Câu hỏi có thể có `source_ref {file_id, table_index, row}` và
  `severity` (`error`, `warning`, `info`). Trợ lý bỏ liên kết sai và giữ câu hỏi. Bảng cũ thiếu `row_numbers`
  dùng số thứ tự dòng đã đọc. Tên bảng giữ tiền tố như `[2] BG` khi gộp nhiều file.
- `POST /chat/stream` (C5, [ADR-0017](../04-decisions/0017-assistant-streaming-over-ws.md)): cùng body như `/chat`,
  trả **NDJSON** (`application/x-ndjson`, 1 dòng JSON / sự kiện, `X-Accel-Buffering: no`):
  `{"type":"status","key","text","state":"running"|"done","detail"?}` (bước: đọc yêu cầu, xem ảnh, tra từng nhóm vật
  liệu theo tên nhóm trong catalog + số mẫu), `{"type":"thinking","delta"}` (gom ≤ 1 lần / 150 ms),
  `{"type":"text","delta"}` (lời nhắn `reply` đọc từ JSON dở dang, không lặp qua các vòng), `{"type":"pending","block":
  "materials"|"inquiry","text"}` (khối tổng thể sắp có, mỗi khối 1 lần),
  `{"type":"blocked","message":"<câu từ chối>"}` (bỏ phần tạm của lượt bị chặn), dòng cuối `{"type":"final","response":
  ChatResponse}` hoặc `{"type":"error","status":422|503|500,"message"}` (cùng nội dung `detail` như `/chat`).
  Provider không stream (Gemini, giả) vẫn có thể gửi `status`, `pending` và `blocked` trước `final`.
- `POST /material-import/chat/stream` (C6): như `/material-import/chat`, NDJSON cùng kiểu sự kiện; bước "Đang đọc
  file", tra giá (công cụ), `pending: import_table` ngay đầu lượt khi file có bảng (lượt nào cũng ghép cột), lời nhắn
  chạy dần từ `message` của `reply`.
- Ảnh phòng lát lại (C5, [ADR-0024](../04-decisions/0024-room-retexture-cockpit-image.md)), bộ prompt `prompts/room_retexture/`:
  - `POST /images/inspect` `{room_photo{data_b64, mime}}` → `{is_room, room_kind, furniture[≤12], visible_surfaces[]}` (chuỗi chat
    Cockpit → DeepSeek, JSON strict); không phải phòng → `422`.
  - `POST /images/edit-request` `{text, inspect, history[]}` → `{scope, reason, changes[{target, action, object, value}], summary_vi}`.
    Lọc 2 lớp (code rồi model), code kiểm lại `changes`; ngoài phạm vi trả câu từ chối của manifest. Không vẽ.
  - `POST /images/generate` `{context, proposal[], material_names, room_photo, surfaces[{surface, material_name, description, swatch?}],
    furniture{mode, keep[]}, inspect, base_image?, changes[]}` → `{image_b64, generator, placeholder, caption, prompt_version}`.
    `IMAGE_GENERATOR=placeholder | cockpit | bridge` (`COCKPIT_IMAGE_MODEL` mặc định `gpt-image-2.5`, `IMAGE_TIMEOUT_S` 180).
    Lỗi: `503` không có dịch vụ / hết lượt, `504` quá giờ, `422` bị từ chối hoặc dữ liệu sai. Không chuyển DeepSeek.

## Đo thực tế (2026-12-16, catalog Hà Nội Q3/2026)
- `gemini-3.5-flash`: lượt hỏi ~30 s, lượt gợi ý 60–150 s (giờ cao điểm). Key free tier: **20 request/ngày** cho
  model này (mỗi lượt 1–4 request) → hết trong buổi thử, báo `503` "hết quota".
- `gemini-3.5-flash-lite`: lượt gợi ý ~8–10 s, gợi ý đủ lót + phủ + bả + trần, quota free cao hơn.
- Catalog chưa có gạch vân gỗ → prompt bắt AI nói thẳng thay vì chọn bừa.

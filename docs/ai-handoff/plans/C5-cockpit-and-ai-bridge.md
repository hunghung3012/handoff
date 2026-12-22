# Kế hoạch: trợ lý gọi Cockpit (chính) → DeepSeek (dự phòng), và bridge Codex CLI kiểu OpenAI (bật tay)

- Mã nghiệp vụ: C5 (+ C6) · Nhánh: `feature/C5-cockpit-ai-bridge` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md). Quyết định của hung (22–23/12/2026) ở mục 1.

## 1. Mục tiêu
1. **Hằng ngày dùng Cockpit**: chat gợi ý vật liệu (C5) và nhập vật liệu qua AI (C6) gọi API kiểu OpenAI của app Cockpit trên máy hung
   (`http://localhost:63888/v1`, model `gpt-6.3-astra`). Đã đo 22/12: chat ~2–3 s, tools `required`, JSON schema strict, stream, ảnh
   đầu vào đều đạt.
2. **Cockpit lỗi / hết lượt / quá giờ → chuyển thẳng DeepSeek** (cổng `gateway` sẵn có) trong cùng lượt. **Không** đi qua bridge.
3. **Bridge Codex CLI** (`services/ai-bridge`, cổng 8004): service nội bộ nói **chuẩn API OpenAI**, phía sau là `codex app-server`. Làm +
   test đầy đủ, nhưng **chỉ bật tay** bằng cấu hình `LLM_PROVIDER=bridge` khi Cockpit hỏng (không nằm trong chuỗi tự chuyển).
4. Phần ảnh trong app: **ngoài phạm vi** kế hoạch này (chờ hung duyệt). Bridge vẫn có `images/*` để sau dùng.

## 2. Phạm vi
Được sửa: `services/assistant/` (llm/, config, .env.example, tests), **mới** `services/ai-bridge/` (toàn bộ), `scripts/dev.ps1`, `scripts/test-all.ps1`
(+ `.sh` nếu có tương ứng), `docs/` (ADR mới, `03-services/`, setup), `README.md` (bảng service nếu có), `AGENTS.md` bản đồ code (1 dòng).
Không được sửa: gateway, estimator, vision, Flutter. Bridge thêm thư viện Python được (fastapi, uvicorn, pydantic, httpx như các service khác).

## 3. Hiện trạng code
| File | Đang làm gì |
|---|---|
| `assistant/src/assistant/llm/openai_compat.py` | `OpenAICompatProvider(name, env_prefix, api_key, base_url, model, …)`: `POST {base}/chat/completions`, tools, stream; luôn `tool_choice="auto"` + 1 lần nhắc (ADR-0016). |
| `assistant/src/assistant/llm/codex_app_server.py` | `CodexAppServerProvider`: 1 `codex app-server` dùng chung, JSONL, tuần tự hoá lượt, dựng lại lịch sử theo thread, ép đầu ra bằng schema để mô phỏng gọi công cụ, stream. |
| `assistant/src/assistant/llm/fallback.py` | `FallbackProvider(primary, secondary)`: primary lỗi `LLMError` → secondary, các vòng sau đi thẳng secondary. |
| `assistant/src/assistant/llm/factory.py` + `config.py` | `LLM_PROVIDER` gemini \| gateway \| codex \| fake; `codex` bọc `FallbackProvider(codex, gateway)`. Khoá trong `.secrets/local.env`. |
| `scripts/dev.ps1` | Mở cửa sổ estimator / vision / assistant / gateway (+ `-Tunnel`). |

## 4. Các bước (mỗi bước 1 commit)

### [1] Assistant: provider Cockpit + chuỗi Cockpit → DeepSeek
- `config.py`: `llm_provider` thêm `"cockpit"`, `"bridge"`. Thêm `cockpit_base_url` (mặc định `http://localhost:63888/v1`), `cockpit_api_key`,
  `cockpit_model` (mặc định `gpt-6.3-astra`), `cockpit_timeout_s` (mặc định 60); `ai_bridge_base_url` (mặc định `http://localhost:8004/v1`),
  `ai_bridge_model` (mặc định `gpt-6.3-astra`), khoá bridge = `internal_key`.
- `OpenAICompatProvider`: thêm tham số `tool_choice_required: bool = False` (mặc định giữ hành vi cũ cho DeepSeek theo ADR-0016). Bật cho Cockpit
  và bridge → gửi `tool_choice="required"` khi `require_tool`, bỏ vòng nhắc.
- `factory.py`: `cockpit` → `FallbackProvider(OpenAICompatProvider(name="cockpit", env_prefix="COCKPIT", …), gateway DeepSeek)` (theo
  `LLM_FALLBACK_PROVIDER`/`LLM_FALLBACK_MODEL` như nhánh codex). `bridge` → tương tự với `name="bridge"`, `env_prefix="AI_BRIDGE"`.
  Cả C5 chat lẫn C6 nhập vật liệu dùng chung `provider()` nên tự theo.
- `.env.example`: hướng dẫn `LLM_PROVIDER=cockpit`; khoá `COCKPIT_API_KEY` để trong `.secrets/local.env` (không lên git).
- Test (`tests/`): factory tạo đúng chuỗi; Cockpit lỗi 503 / timeout → câu trả lời từ DeepSeek, `provider` ghi đúng; `tool_choice_required`
  gửi `required`; DeepSeek vẫn gửi `auto`. Dùng `httpx.MockTransport`, không gọi mạng.

### [2] ai-bridge: khung service + chat không stream
- `services/ai-bridge/` (uv, như assistant): `src/ai_bridge/{main.py,config.py,codex.py,openai_types.py}`, `tests/`, `README` ngắn, `.env.example`.
- `codex.py`: chuyển (copy rồi gọn lại) phần `_Server` + dựng lượt từ `assistant/llm/codex_app_server.py`: **chỉ bật `codex app-server` khi có
  yêu cầu đầu tiên**, tắt sau `AI_BRIDGE_IDLE_S` (mặc định 600) không dùng; hàng đợi `AI_BRIDGE_CONCURRENCY` (mặc định 1); timeout mỗi lượt.
- API (chỉ nghe `127.0.0.1`, xác thực `Authorization: Bearer <INTERNAL_KEY>` hoặc `X-Internal-Key`; sai → 401):
  - `GET /health` → `{status, codexLoggedIn?, running, queue}`; `GET /v1/models` → model chat cấu hình + `gpt-image-2`.
  - `POST /v1/chat/completions` (không stream): `messages` (system / user / assistant có tool_calls / tool), `tools`, `tool_choice`
    (`auto` | `required` | `none` | tên), `response_format` (`text` | `json_object` | `json_schema`), `reasoning_effort`, nội dung ảnh
    (`image_url` data URL hoặc http) → định dạng OpenAI (`choices[0].message` có `content` hoặc `tool_calls`, `finish_reason`, `usage`).
  - Lỗi Codex → mã chuẩn: hết lượt / rate limit → 429 (`Retry-After` nếu biết), chưa đăng nhập → 503, quá giờ → 504, sai yêu cầu → 400; thân
    lỗi kiểu OpenAI `{error: {message, type, code}}`.
- Test với **Codex giả** (script Python giả lập app-server JSONL trong `tests/`), không tốn lượt: chat thường, tools required, json_schema,
  ảnh đầu vào được chuyển đi, lỗi 429/503/504, 401.

### [3] ai-bridge: stream
`stream: true` → SSE chuẩn OpenAI (`data: {choices:[{delta…}]}` … `data: [DONE]`), cả nội dung chữ lẫn `tool_calls` (arguments theo từng
mảnh). Test với Codex giả.

### [4] ai-bridge: tạo / sửa ảnh
- `POST /v1/images/generations` `{prompt, size?, n=1}` → `{created, data:[{b64_json}]}`; `POST /v1/images/edits` (multipart `image` + `prompt`,
  hoặc JSON có `image` data URL) → như trên. Bên trong: 1 lượt Codex trong **thư mục tạm riêng**, prompt có `$imagegen` + yêu cầu lưu `out.png`,
  chờ file, kiểm chữ ký PNG, trả base64, xoá thư mục tạm. Timeout mặc định 240 s.
- Test với Codex giả (tạo file PNG giả); thiếu file / không phải PNG → 502 rõ lý do.

### [5] Assistant trỏ được sang bridge + chạy thử thật
- `LLM_PROVIDER=bridge` chạy được qua bridge (test tích hợp: bật app FastAPI của bridge trong test với Codex giả, assistant gọi qua HTTP).
- `scripts/dev.ps1`: tham số `-Bridge` mở thêm cửa sổ `ai-bridge :8004` (mặc định **không** mở). `scripts/test-all.*` thêm `services/ai-bridge`.
- Chạy thật 1 lần (Claude làm): bridge + Codex thật: 1 câu chat, 1 lượt tools required, 1 ảnh nhỏ. Ghi kết quả vào báo cáo.

### [6] Docs
ADR mới (số tiếp theo): "Cockpit làm nguồn chính, DeepSeek dự phòng tự động, bridge Codex CLI bật tay" (lý do: nhanh, đủ khả năng; rủi ro phần
mềm bên thứ 3 / gộp tài khoản; bridge giữ để không phụ thuộc). `docs/03-services/ai-bridge.md` (API, cấu hình, giới hạn: chỉ máy có Codex đăng
nhập, ảnh tốn lượt 3–5 lần, chỉ localhost). Cập nhật `03-services/assistant.md`, `AGENTS.md` bản đồ code, `docs/setup/local-environment.md`
(khoá Cockpit trong `.secrets/local.env`, bật bridge bằng `-Bridge`). ADR-0018 ghi chú "provider codex trong assistant giữ lại, bridge là cách
mới dùng chung".

## 5. Test bắt buộc
Assistant `uv run pytest`; ai-bridge `uv run pytest` (+ ruff); cuối cùng `scripts/test-all.ps1` (hoặc từng phần nếu thư mục thiếu `.env`).

## 6. Tiêu chí xong
- [ ] `LLM_PROVIDER=cockpit`: chat C5 + nhập C6 đi qua Cockpit; Cockpit lỗi thì DeepSeek trả lời trong cùng lượt, ghi đúng provider.
- [ ] Bridge: chat (tools, json schema, ảnh đầu vào), stream, tạo / sửa ảnh, lỗi đúng mã; chỉ localhost + khoá; bật Codex khi cần, tắt khi rảnh.
- [ ] `LLM_PROVIDER=bridge` chạy được; `dev.ps1 -Bridge`; test-all có bridge; docs + ADR.

## 7. Ngoài phạm vi
Ảnh trong app (minh hoạ, lát lại ảnh phòng); nginx mở ra internet; bỏ provider `codex` cũ trong assistant; tự chuyển Cockpit → bridge.

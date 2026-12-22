# Kế hoạch: Não trợ lý AI chạy bằng Codex CLI (GPT-6.3 Astra), DeepSeek dự phòng tự động

- Mã nghiệp vụ: C5 (chat gợi ý vật liệu) + C6 (nhập vật liệu qua AI) · Nhánh: `feat/C5-codex-provider`
- Người review: AI kiến trúc (thread dự án) · Làm theo [`../PROTOCOL.md`](../PROTOCOL.md).
- **Làm sau khi `feat/C5-assistant-streaming` đã merge vào main** (cần `generate_stream`, `StreamEvent`, `ReplyWatcher`). Chưa merge → dừng, hỏi.

## 1. Mục tiêu (người dùng thấy gì)
hung chốt 22/12/2026:
1. Trợ lý AI (chat gợi ý vật liệu **và** nhập vật liệu qua AI) dùng **Codex CLI** đã đăng nhập ChatGPT trên máy hung, model **GPT-6.3 Astra**, mức suy nghĩ **low**. Không cần API key: Codex dùng tài khoản ChatGPT, trừ vào hạn mức ChatGPT của hung.
2. Gọi qua **`codex app-server`** để chữ chạy dần (streaming). Mỗi lượt chat hiện thành 1 cuộc trong app Codex: hung chấp nhận.
3. Codex lỗi (chưa cài, chưa đăng nhập, hết hạn mức, quá giờ, trả sai) → **tự chuyển sang DeepSeek** (`gateway` + `deepseek-v4.1-flash`) cho lượt đó, tin nhắn ghi đúng model đã trả lời (vd. `gateway:deepseek-v4.1-flash`).
4. Tạm thời chỉ chạy trên máy hung; máy khác tính sau (máy không có Codex → tự dùng DeepSeek, không lỗi).
5. Bỏ hẳn Haiku khỏi danh sách model (hung 22/12: không cần nữa). Code DeepSeek giữ nguyên làm dự phòng.
Đổi qua lại vẫn 1 dòng `.env`: `LLM_PROVIDER=codex` ↔ `LLM_PROVIDER=gateway`.

## 2. Phạm vi
Được sửa / thêm: `services/assistant/src/assistant/llm/` (`codex_app_server.py`, `fallback.py` mới; `base.py`, `factory.py`, `openai_compat.py` chỉ phần `raw` ở bước [2]), `config.py`, `main.py` (`/health`), `agent.py` + `import_agent.py` (chỉ dòng ghi `model` ở bước [5]), `tests/`, `.env.example`, docs mục 6. Script thử `services/assistant/scripts/codex_probe.py` (bước [0]).
Không được sửa: prompt, gateway, app Flutter, schema DB, `.secrets`. Không thêm thư viện Python (subprocess + json chuẩn).

## 3. Hiện trạng + điều đã biết về Codex
| Chỗ | Đang làm gì |
|---|---|
| `llm/base.py` | `LLMProvider.generate` / `generate_stream(on_event)` → `Completion(text, tool_calls, raw, usage)`; `Message.raw` gửi lại nguyên văn ở lượt sau. |
| `llm/openai_compat.py` | Cổng vibi.top; dùng `m.raw` của assistant nguyên văn. |
| `llm/partial_json.py` `ReplyWatcher` | Đọc JSON dở dang của `reply` → `text` / `pending`. |
| `agent.py`, `import_agent.py` | Vòng gọi công cụ; ghi `model=f"{llm.name}:{llm.model}"`. |
| Máy hung | Codex CLI 0.179.0, đã đăng nhập ChatGPT, danh sách model có GPT-6.3-Astra (chưa ai gọi thử). Cuộc tạo bằng `codex exec` bị ẩn trong app Codex; cuộc qua `codex app-server` thì hiện. |

Tài liệu Codex (https://learn.chatgpt.com/docs/app-server, https://learn.chatgpt.com/docs/non-interactive-mode), đọc 22/12:
- `codex app-server` nói JSON-RPC 2.0 qua stdio, mỗi dòng 1 JSON (không có trường `"jsonrpc"`). Bắt tay: `initialize` (`clientInfo: {name, title, version}`) → gửi thông báo `initialized`.
- `thread/start {model}` → `turn/start {threadId, input: [{type:"text", text}], effort}`. Thông báo: `item/started`, `item/agentMessage/delta`, `item/completed` (`item.type == "agentMessage"`), `turn/completed` (`turn.status`), lỗi `error`. `turn/interrupt` để huỷ.
- **Chưa xác nhận** trên tài liệu: ép JSON theo schema (`outputSchema`) ở `turn/start`, ảnh đầu vào (`localImage`/`image`), sandbox / approval / cwd / tắt công cụ của Codex, delta của phần suy nghĩ, số token, tên model chính xác. → **Bước [0] đo thật.**
- Codex **không có** công cụ do app tự khai báo (function calling kiểu API). → Giả lập: mỗi bước, Codex trả 1 JSON cố định liệt kê lời gọi công cụ (bước [3]). Agent / prompt / kiểm mã vật liệu không đổi.

## 4. Các bước (mỗi bước 1 commit)

### [0] Đo thật giao thức Codex trên máy hung (script, không đụng code service)
`services/assistant/scripts/codex_probe.py` (C5 [0]): mở `codex app-server`, bắt tay, rồi lần lượt thử và **in ra JSON thô** (che mọi chuỗi giống token / email):
1. `codex app-server generate-json-schema --out <tmp>` (hoặc `generate-ts`) nếu có → chép các file schema liên quan `thread/start`, `turn/start`, thông báo vào `docs/ai-handoff/reports/C5-codex-provider-protocol/` (để review).
2. `model/list` (nếu có) → tên model chính xác của GPT-6.3 Astra (dự đoán `gpt-6.3-astra`).
3. Lượt chữ đơn giản với `effort: "low"`: thời gian tới delta đầu, tổng thời gian, các loại thông báo nhận được.
4. Lượt có `outputSchema` (schema bước [3]) → có ép đúng JSON không, delta có chạy dần không.
5. Lượt có ảnh nhỏ (đường dẫn file tạm) → trường nhập ảnh đúng tên gì.
6. Tham số an toàn: `cwd` thư mục tạm rỗng, sandbox chỉ đọc, approval "never", tắt shell / web search (tên trường thật).
7. Lượt bị lỗi giả (model sai tên) → dạng lỗi.
Ghi kết quả thành bảng vào report (mục "Đo giao thức"). **Thiếu `outputSchema` hoặc không tắt được việc Codex chạy lệnh shell → dừng, hỏi** (không làm tiếp bước sau).
Commit: script + thư mục schema.

### [1] Bỏ Haiku khỏi danh sách model
`config.py`: `llm_gateway_models` mặc định còn `["deepseek-v4.1-flash", "gpt-6-luna"]`. Sửa test / docs / `.env.example` nhắc Haiku (ADR-0016 giữ nguyên lịch sử, chỉ thêm dòng "22/12: bỏ Haiku" ở ADR mới bước [7]).

### [2] `raw` gắn tên nhà cung cấp (để chuyển dự phòng giữa lượt an toàn)
`base.py`: thêm `Message.raw_provider: str | None = None`; `Completion` thêm `provider: str | None`, `model: str | None` (ai đã trả lời thật). Agent khi lưu assistant message ghi `raw_provider=c.provider or llm.name`.
`openai_compat.py` + `gemini.py`: chỉ dùng `m.raw` khi `m.raw_provider in (None, self.name)`; khác → dựng lại message từ `text` + `tool_calls` (đã có nhánh này). Test: transcript có raw của nhà cung cấp khác vẫn gửi đúng.

### [3] `CodexAppServerProvider`
`llm/codex_app_server.py` (C5 [3]). Dùng đúng tên trường đã đo ở [0].
- **Tiến trình**: 1 tiến trình `codex app-server` sống lâu, mở lười lần gọi đầu; `threading.Lock` (1 lượt 1 lúc, đồ án 1 người dùng); chết thì mở lại ở lần sau. `cwd` = thư mục tạm rỗng riêng của service. Đóng khi tắt service (`atexit`).
- **Mỗi lượt chat** (1 lần `generate`/`generate_stream`):
  - Nếu message assistant cuối trong transcript có `raw_provider == "codex"` và `raw["thread_id"]` còn sống → **dùng lại thread**, `input` chỉ gồm phần mới (kết quả công cụ + tin user mới). Không có → `thread/start` mới, `input` = toàn bộ transcript dựng thành chữ.
  - Dựng chữ: `system` + mô tả công cụ (tên, mô tả, JSON Schema tham số) + quy tắc "Chỉ trả JSON đúng schema, không chạy lệnh, không đọc file" + lịch sử (`Người dùng:` / `Trợ lý:` / `Kết quả công cụ <tên>:` JSON). Ảnh → file tạm + trường ảnh đo ở [0].
  - `outputSchema` (strict): `{"type":"object","additionalProperties":false,"required":["calls"],"properties":{"calls":{"type":"array","minItems":1,"items":{"type":"object","additionalProperties":false,"required":["name","args_json"],"properties":{"name":{"type":"string","enum":["<tên các công cụ được phép>"]},"args_json":{"type":"string"}}}}}}`
    (`args_json` là chuỗi JSON vì schema strict không nhận object tự do.) `require_tool=False` → thêm `"text"` tuỳ chọn.
  - `turn/start` với `model` (vd. `gpt-6.3-astra`), `effort: low` (từ config), các tham số an toàn ở [0].
- **Stream**: `item/agentMessage/delta` → nối chuỗi ngoài; đọc dở dang (`pydantic_core.from_json(allow_partial="trailing-strings")`): khi `calls[i].name == "reply"` thì phần `args_json` dài thêm → phát `StreamEvent("tool_args", delta, tool_index=i, tool_name="reply")` (để `ReplyWatcher` có sẵn làm phần chữ chạy dần + khung xương). Delta suy nghĩ (nếu [0] thấy có) → `"thinking"`. **Không** phát chữ thô của Codex thành `text` (chữ thô là JSON).
- **Kết quả**: `item/completed` agentMessage → parse JSON, từng `args_json` → `json.loads` (lỗi → `LLMError(retryable=True)`), `ToolCall(name, args, id=f"codex_{turn}_{i}")`. `raw = {"thread_id": …, "turn_id": …}`, `raw_provider="codex"`, `provider="codex"`, `model`.
- **Chặn**: thấy `item/started` loại chạy lệnh / sửa file / web search → `turn/interrupt` + `LLMError("Codex định chạy lệnh, đã chặn")`. Quá `codex_turn_timeout_s` (mặc định 120) → `turn/interrupt` + `LLMError(retryable=True)`. `turn.status != completed`, `error`, tiến trình chết, chưa đăng nhập (thông báo lỗi auth) → `LLMError` có lý do tiếng Việt ("Codex chưa đăng nhập ChatGPT", "hết hạn mức ChatGPT"…). Không log nội dung prompt; không log token / email.
- Test (`tests/test_codex_app_server.py`): **app-server giả** = script Python nhỏ trong `tests/fakes/` nói đúng giao thức JSONL (đọc stdin, trả thông báo soạn sẵn theo kịch bản). Ca: lượt thường; nhiều công cụ; `reply` chạy dần → đúng chuỗi delta; dùng lại thread ở vòng 2 (chỉ gửi phần mới); `args_json` hỏng; Codex chạy lệnh → bị chặn; quá giờ → interrupt; tiến trình chết → mở lại lần sau.

### [4] Dự phòng tự động `FallbackProvider`
`llm/fallback.py` (C5 [4]): `FallbackProvider(primary, secondary)` cũng là `LLMProvider`.
- Gọi `primary`; `LLMError` (bất kỳ) hoặc chưa cấu hình → log 1 dòng lý do, **gọi `secondary` với cùng transcript** (raw của Codex bị bỏ nhờ [2]). Đã chuyển sang `secondary` trong 1 lượt chat thì các vòng sau của lượt đó **đi thẳng `secondary`** (nhận biết: message assistant cuối có `raw_provider == secondary.name`).
- `secondary` cũng lỗi → ném lỗi của `secondary` kèm lý do của `primary`.
- `name`/`model` = của primary; `Completion.provider/model` = ai trả lời thật.
`factory.py`: `LLM_PROVIDER=codex` → `FallbackProvider(CodexAppServerProvider(...), <gateway provider>)` khi `LLM_FALLBACK_PROVIDER=gateway` (mặc định), không có dự phòng khi `LLM_FALLBACK_PROVIDER=none`.
Test: primary lỗi → secondary trả lời, `Completion.model` đúng; chuyển giữa lượt dính luôn secondary; cả 2 lỗi.

### [5] Ghi đúng model đã trả lời + cấu hình + `/health`
- `agent.py` / `import_agent.py` ghi `model=f"{c.provider}:{c.model}"` của lần trả lời cuối (`reply` hoặc chữ thường). Nếu thiếu thông tin thì dùng `llm.name:llm.model`.
- `config.py`: `llm_provider: Literal["gemini","gateway","codex","fake"]`; `codex_bin: str = "codex"`; `codex_model: str = "gpt-6.3-astra"` (tên thật lấy từ [0]); `codex_reasoning_effort: Literal["low","medium","high"] = "low"`; `codex_turn_timeout_s: float = 120.0`; `llm_fallback_provider: Literal["gateway","none"] = "gateway"` (dùng `LLM_GATEWAY_*` + `llm_fallback_model`); `llm_fallback_model: str = "deepseek-v4.1-flash"`. (`LLM_MODEL` vẫn là model của provider chính; với `codex` dùng `CODEX_MODEL` cho rõ.)
- Với Codex, `is_configured` trả về true nếu `shutil.which` tìm thấy `codex_bin` hoặc đã bật gateway dự phòng và có đủ key cùng URL.
- `/health` trả `fallback` gồm `provider` và `model` khi bật dự phòng, còn lại là `null`. Khi chọn Codex, `model` chính là `CODEX_MODEL` và trường `codex` gồm `found`, `model`, `effort`. Không gọi Codex trong `/health`.
- `.env.example` giữ mặc định `LLM_PROVIDER=gateway` để dùng được trên máy không có Codex. Khối Codex minh hoạ `LLM_PROVIDER=codex` và ghi rõ chỉ chạy trên máy đã `codex login`. Bước [6] bật Codex trong `.env` riêng trên máy hung.

### [6] Chạy thật trên máy hung (không commit bí mật)
1. `services/assistant/.env`: `LLM_PROVIDER=codex`, `CODEX_MODEL=<tên đo ở [0]>`, `CODEX_REASONING_EFFORT=low`, `LLM_FALLBACK_PROVIDER=gateway`, `LLM_FALLBACK_MODEL=deepseek-v4.1-flash` (giữ các dòng `LLM_GATEWAY_*` / DeepSeek cũ).
2. `uv run pytest -m live -s` + chạy app (`scripts/dev.ps1`), gửi yêu cầu mẫu ở chat trợ lý và 1 file nhập vật liệu mẫu. Đo: thời gian lượt hỏi / lượt gợi ý / lượt nhập, chữ có chạy dần không, thinking có không, model ghi trong tin nhắn.
3. Thử dự phòng: đặt tạm `CODEX_BIN=codex-khong-co` → lượt chat vẫn trả lời bằng DeepSeek, tin nhắn ghi `gateway:deepseek-v4.1-flash`. Trả lại cấu hình.
4. Ảnh chụp app lúc đang chạy + xong (400 px) → `docs/ai-handoff/reports/C5-codex-provider-images/`.

### [7] Docs + ADR
ADR mới `docs/04-decisions/0018-codex-cli-provider.md`: dùng Codex CLI app-server (tài khoản ChatGPT, không API key) làm não mặc định trên máy dev, giả lập gọi công cụ bằng `outputSchema`, chặn Codex chạy lệnh, dự phòng DeepSeek tự động, chỉ chạy máy đã đăng nhập; bỏ Haiku (bổ sung ADR-0016). README ADR thêm dòng. `docs/03-services/assistant.md` (provider, biến môi trường, cách đổi), `docs/setup/local-environment.md` (cài + `codex login`, kiểm `codex --version`).

## 5. Test bắt buộc
Test từng bước; chỉ sửa service assistant → `uv run pytest` + `uv run ruff check` (không cần test-all). Bước [6] chạy thật.

## 6. Docs
Như bước [7].

## 7. Tiêu chí xong
- [ ] `LLM_PROVIDER=codex`: chat gợi ý vật liệu và nhập vật liệu qua AI trả lời bằng GPT-6.3 Astra, tin nhắn ghi `codex:<model>`.
- [ ] Chữ chạy dần (nếu [0] xác nhận app-server có delta), có các bước tra catalog + khung xương như streaming hiện tại.
- [ ] Codex không chạy được lệnh shell / sửa file (bị chặn, có test).
- [ ] Codex lỗi / không có → lượt đó tự trả lời bằng DeepSeek, ghi đúng model; `LLM_FALLBACK_PROVIDER=none` thì báo lỗi rõ.
- [ ] `LLM_PROVIDER=gateway` vẫn chạy như cũ; Haiku không còn trong danh sách.
- [ ] Test + ruff sạch; report có bảng đo giao thức [0] và số đo [6].

## 8. Ngoài phạm vi
Chạy Codex trên máy khác / server; chọn model theo từng lượt từ app; đổi prompt cho hợp Astra; giảm số vòng tra catalog.

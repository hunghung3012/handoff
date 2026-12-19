# Kế hoạch: Đổi não trợ lý AI sang cổng LLM vibi.top (Claude Haiku 5.5 / DeepSeek / GPT, đổi model bằng 1 dòng .env)

- Mã nghiệp vụ: C5 (dùng chung cho nhập vật liệu qua AI C6/ADR-0013) · Nhánh: `feat/C5-llm-gateway` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md).

## 1. Mục tiêu (người dùng thấy gì)
Chat AI gợi ý vật liệu và "nhập vật liệu qua AI" chạy bằng model qua **cổng vibi.top** (kiểu OpenAI) thay Gemini, hành vi giữ nguyên (hỏi lại,
gợi ý danh sách, xem ảnh phòng, ghép cột bảng giá). hung đổi model chỉ bằng **1 dòng** trong `services/assistant/.env`:

```
LLM_PROVIDER=gateway
LLM_MODEL=deepseek-v4.1-flash    # mặc định: tiếng Việt chuẩn, giải thích kỹ (mục 3)
# LLM_MODEL=claude-haiku-5-5      # nhanh + rẻ hơn ~3 lần, nhưng tiếng Việt hay sai chính tả
# LLM_MODEL=gpt-6-luna            # không khuyên dùng (hay hỏi lại, quên gửi danh sách)
```

Muốn quay lại Gemini: `LLM_PROVIDER=gemini` + `LLM_MODEL=gemini-3.5-flash-lite`. Không sửa prompt, gateway, app.
Mỗi câu trả lời vẫn ghi `model` (vd. `gateway:claude-haiku-5-5`) như hiện nay.

## 2. Phạm vi
Được sửa / thêm:
- `services/assistant/src/assistant/llm/` (thêm `openai_compat.py`, `schema.py`; sửa `factory.py`; `gemini.py` chỉ đổi import `_schema`)
- `services/assistant/src/assistant/config.py`, `src/assistant/main.py` (chỉ `/health`)
- `services/assistant/tests/` (thêm `test_openai_compat.py`, `test_factory.py`; sửa điều kiện bỏ qua ở `test_live.py`)
- `services/assistant/.env.example`, `pyproject.toml` (chỉ dòng `markers`)
- Docs ở mục 6.

Không được sửa: `agent.py`, `import_agent.py`, `prompts/`, gateway, app Flutter, `.secrets/` (hung tự dán key).
**Không thêm thư viện** (không dùng SDK `openai`): gọi REST bằng `httpx` như `gemini.py`.

## 3. Hiện trạng code
| File | Đang làm gì |
|---|---|
| `llm/base.py` | Interface `LLMProvider.generate(system, messages, tools, *, require_tool)` → `Completion(text, tool_calls, raw, usage)`. `Message.raw` = dữ liệu riêng của nhà cung cấp, gửi lại nguyên văn ở lượt sau. `LLMError(retryable)`. |
| `llm/gemini.py` | `GeminiProvider` REST. Hàm `_schema()` bỏ khoá `$…` khỏi JSON Schema. Thử lại 429/500/503 (2 s, 4 s). |
| `llm/factory.py` | `create_provider(s)` chọn theo `s.llm_provider` (`gemini` / `fake`). |
| `config.py` | `llm_provider: Literal["gemini","fake"]`, `llm_model`, `llm_timeout_s=90`, `llm_thinking="low"` (chỉ Gemini), `gemini_api_key`, `gemini_base_url`. Đọc `.env` của service + biến môi trường (biến môi trường thắng). |
| `main.py` `/health` | `configured = bool(s.gemini_api_key) or s.llm_provider != "gemini"`. |
| `agent.py`, `import_agent.py` | Luôn gọi `generate(..., require_tool=True)`; câu trả lời cuối là công cụ `reply`. Nếu model trả chữ không gọi công cụ → coi là lời nhắn (đã có, không sửa). Lượt có ảnh: `Message.images` (base64). |
| `tests/test_live.py` | Bỏ qua khi không có `GEMINI_API_KEY`. |
| `scripts/dev.ps1` | Nạp `.secrets/local.env` vào biến môi trường rồi mở assistant → `LLM_GATEWAY_API_KEY`, `LLM_GATEWAY_BASE_URL` tự tới service (không sửa script). |

Điểm riêng của DeepSeek (tài liệu chính thức api-docs.deepseek.com, đọc 19/12/2026), **phải tôn trọng**:
- API kiểu OpenAI: `POST {base_url}/chat/completions`, header `Authorization: Bearer <key>`.
- Chế độ suy nghĩ (thinking) **bật mặc định**. Tắt bằng `reasoning_effort: "none"`; bật: `low` / `high` / `max`.
- `tool_choice: "required"` **bị từ chối (400) khi đang thinking**. Chỉ dùng `required` khi `reasoning_effort = none`.
- Khi thinking + có tools: phải **gửi lại `reasoning_content`** của mọi lượt assistant trước, thiếu là 400.
- Ảnh: phần `{"type":"image_url","image_url":{"url":"data:<mime>;base64,<…>"}}` trong tin nhắn user.
- Key của hung là key **cổng trung gian** vibi.top (new-api), key đang cho 3 model: `claude-haiku-5-5`, `deepseek-v4.1-flash`, `gpt-6-luna`
  (cùng giá ~$0,1/$0,5 mỗi triệu token). Base URL lấy từ `LLM_GATEWAY_BASE_URL` (giá trị chỉ ở `.secrets/local.env`), không ghi cứng.
  Cả 3 đều gọi qua `/v1/chat/completions` kiểu OpenAI → **1 lớp provider dùng chung**, không viết lớp riêng từng hãng.

**Đo thật qua cổng vibi.top (AI kiến trúc gọi thử 19/12/2026, deepseek-v4.1-flash)** — quan trọng hơn tài liệu gốc:
| Gửi | Kết quả |
|---|---|
| `tool_choice: "required"` (có/không `reasoning_effort`, có/không `thinking.disabled`) | **Hỏng**: 200 nhưng `tool_calls` rỗng, lời gọi công cụ bị nhét thành **chữ JSON** trong `content` (`[{"name":"reply","parameters":{…}}]`). |
| `tool_choice: {"type":"function",…}` (chỉ định tên) | Hỏng y như trên. |
| `tool_choice: "auto"` + `reasoning_effort` `none` / `low` / `high` | **Đúng**: `tool_calls` chuẩn, ~2–5 s. `high` có `reasoning_content`. |
| Ảnh `image_url` base64 + `reasoning_effort: none` | Đúng (nhận ra màu ảnh), ~3 s. |
| `deepseek-v4-pro` | 503 `model_unavailable` lúc thử → đã bỏ khỏi key. |

**Bài đo so sánh 3 model (19/12/2026, AI kiến trúc)**: cùng 1 yêu cầu "Phân khúc trung bình. Phòng khách lát gạch vân đá
sáng 60x60. WC lát sàn chống trơn, ốp tường gạch trắng.", catalog giả 6 mã, công cụ `search_materials` + `reply`,
`tool_choice=auto`, `reasoning_effort=none`, mỗi model 2 lần:
| Model | Thời gian / lượt | Kết quả | Ảnh |
|---|---|---|---|
| `claude-haiku-5-5` | **11–14 s** | 2/2 lần `review`, đủ 6 dòng (gạch + vữa), đúng 3/3 gạch, không bịa mã | lúc thử 524/503 (cổng) → bước [6] thử lại |
| `deepseek-v4.1-flash` | 18–23 s | 2/2 lần `review`, đủ 6 dòng, đúng 3/3, không bịa mã | OK (~3,6 s) |
| `gpt-6-luna` | 8–16 s | 2/2 lần `gather` (hỏi lại dù đủ thông tin), 1 lần không gửi danh sách | OK |
So nguyên văn (lần chạy thứ 3): danh sách vật liệu 2 model **giống hệt** (6 dòng). Khác ở lời nhắn: Haiku sai chính tả
("Vừa xi măng" thay "Vữa", "Mört bed", "kết dán") và lộ lời hệ thống ("không bịa mã"); DeepSeek tiếng Việt chuẩn, chia theo
khu vực, nói lý do (gạch nhám, ô nhỏ dễ thoát nước), tự nhắc "tường phòng khách chưa chọn". Token/lượt: Haiku ~$0,01,
DeepSeek ~$0,03. DeepSeek chậm hơn (18–64 s).
⇒ hung chốt 19/12: mặc định `deepseek-v4.1-flash` (chất lượng chữ là thứ người dùng thấy), dự phòng `claude-haiku-5-5`.
⇒ **Không bao giờ gửi `required` / chỉ định tên** tới nhà cung cấp này; luôn `auto`, ép gọi công cụ bằng vòng nhắc ở provider (bước [2]).

## 4. Các bước (mỗi bước 1 commit)

### [1] Tách hàm làm sạch JSON Schema dùng chung
- Thêm `llm/schema.py`: `clean_schema(s)` (đúng logic `_schema` hiện tại, docstring `C5 [1]`).
- `gemini.py`: xoá `_schema`, import `clean_schema`. Không đổi gì khác.
- `uv run pytest` xanh (không đổi hành vi).

### [2] `OpenAICompatProvider`: nhà cung cấp kiểu OpenAI Chat Completions
File `llm/openai_compat.py`, lớp `OpenAICompatProvider(LLMProvider)`; dùng lại được cho mọi cổng OpenAI-compatible.
Cổng vibi.top = 1 cấu hình của lớp này (`name="gateway"`), model nào cũng đi qua đây.

```python
def __init__(self, *, name: str, api_key: str, base_url: str, model: str, timeout_s: float = 90.0,
             reasoning_effort: str | None = None, temperature: float | None = 0.3,
             client: httpx.Client | None = None)
```
- Thiếu `api_key` → `LLMError("Chưa cấu hình LLM_GATEWAY_API_KEY (đặt trong .secrets/local.env)")`; thiếu `base_url`
  → `LLMError("Chưa cấu hình LLM_GATEWAY_BASE_URL …")`. Tên biến truyền vào lớp (tham số `env_prefix`), không ghi cứng trong lớp.
- URL = `base_url.rstrip("/") + "/chat/completions"`.

**Đổi `Message` → message OpenAI** (`_messages(system, messages)`):
- Đầu tiên `{"role":"system","content": system}`.
- `user`: không ảnh → `content` là chuỗi; có ảnh → `content` là list `[{"type":"text","text":…}, {"type":"image_url","image_url":{"url":"data:{mime};base64,{data}"}}…]`.
- `assistant` có `raw` → gửi lại **nguyên văn** `raw` (dict message model trả về, giữ `reasoning_content`, `tool_calls`).
  Không có `raw` (lịch sử chat từ gateway, chỉ chữ) → `{"role":"assistant","content": text}`; có `tool_calls` mà không `raw`
  → dựng `tool_calls` chuẩn OpenAI (`id`, `type:"function"`, `function.name`, `function.arguments = json.dumps(args, ensure_ascii=False)`).
- `tool` → **mỗi** `ToolResult` là 1 message `{"role":"tool","tool_call_id": r.call.id, "content": json.dumps(r.content, ensure_ascii=False)}`.

**Body**:
```python
{"model": model, "messages": …, "stream": False}
+ {"tools": [{"type":"function","function":{"name","description","parameters": clean_schema(...)}}]}  # nếu có tools
+ tool_choice  (quy tắc dưới)
+ {"reasoning_effort": reasoning_effort}  # nếu khác None
+ {"temperature": temperature}            # nếu khác None (model đang thinking thì bỏ qua, không lỗi)
```
Quy tắc `tool_choice` (lý do: bảng đo ở mục 3; DeepSeek gốc cũng trả 400 với `required` khi thinking):
- có tools → luôn `"auto"`; không tools → không gửi `tool_choice`.
- **Giữ hợp đồng `require_tool=True` ở trong provider**: nếu kết quả không có `tool_calls` hợp lệ, gọi lại **1 lần**,
  thêm vào cuối hội thoại message assistant vừa trả (nguyên `raw`) + 1 message user
  `"[Hệ thống] Không trả lời bằng chữ. Gọi đúng 1 công cụ trong danh sách (câu trả lời cuối dùng công cụ reply)."`.
  Lần 2 vẫn không có → trả `Completion` như nhận được (agent đã có nhánh coi chữ là lời nhắn). Không tự đoán/parse
  JSON trong `content` thành lời gọi công cụ (không vá kiểu chữa cháy).
- `usage` của 2 lần cộng lại; ghi log `info` "nhắc gọi công cụ" (không log nội dung).

**Đọc kết quả**: `choices[0].message`.
- Không có `choices` / không `message` → `LLMError("<name> không trả nội dung (<finish_reason hoặc 'không rõ'>)")`.
- `text = message.content or None` (không lấy `reasoning_content` làm câu trả lời).
- `tool_calls`: `ToolCall(name=fc.function.name, args=json.loads(fc.function.arguments or "{}"), id=fc.id)`.
  `arguments` không phải JSON hợp lệ / không phải object → `LLMError("<name> trả tham số công cụ sai JSON: …", retryable=True)`.
- `raw = message` (dict, đặt `role="assistant"` nếu thiếu, **giữ `reasoning_content`**). `usage = data.get("usage") or {}`.

**Gửi + thử lại** (`_post`, cùng kiểu `gemini.py`): 3 lần, chờ 2 s rồi 4 s, thử lại khi lỗi mạng hoặc HTTP
429/500/502/503/504. Lỗi ≥ 400 khác: `LLMError(f"{name} trả {status}: {error.message}")`, lấy `error.message` từ JSON nếu có.
Riêng 401/403 thêm gợi ý "kiểm tra LLM_GATEWAY_API_KEY / Model Limits của key"; 503/524 `model_unavailable` sau 3 lần → `LLMError(retryable=True)` "model tạm không có, đổi LLM_MODEL".
**Không bao giờ** ghi key vào thông báo lỗi / log.

Docstring đầu file + lớp: `C5 [2]: …`.

### [3] Cấu hình + chọn nhà cung cấp
`config.py`:
```python
llm_provider: Literal["gemini", "gateway", "fake"] = "gemini"   # đổi mặc định ở bước [5], không ở đây
llm_gateway_api_key: str = ""
llm_gateway_base_url: str = ""
# Các model key cho phép (khớp màn "Model Limits"). Sai tên → báo lỗi lúc khởi động, không đợi lượt chat.
llm_gateway_models: list[str] = ["claude-haiku-5-5", "deepseek-v4.1-flash", "gpt-6-luna"]
# none = tắt suy nghĩ (nhanh, khuyên dùng). low|high|max = bật (chậm hơn, phải gửi lại reasoning_content).
llm_reasoning_effort: Literal["none", "low", "high", "max"] = "none"
```
`llm_timeout_s` mặc định nâng lên `120` (v4-pro chậm hơn). Comment `llm_thinking` ghi rõ "chỉ Gemini".

`factory.py`:
- Nhánh `gateway`: kiểm `s.llm_model in s.llm_gateway_models`, sai → `ValueError("LLM_MODEL '<x>' không có trong LLM_GATEWAY_MODELS: …")`.
  Trả `OpenAICompatProvider(name="gateway", env_prefix="LLM_GATEWAY", api_key=s.llm_gateway_api_key, base_url=s.llm_gateway_base_url,
  model=s.llm_model, timeout_s=s.llm_timeout_s, reasoning_effort=s.llm_reasoning_effort)`.
- Thêm `is_configured(s) -> bool`: gemini → có key; gateway → có key **và** base URL; fake → True.

`main.py` `/health`: `configured = is_configured(s)` (giữ các trường khác).

`tests/test_live.py`: bỏ qua khi `not is_configured(get_settings()) or get_settings().llm_provider == "fake"`,
lý do "cần cấu hình LLM thật". `pyproject.toml` marker `live`: "gọi LLM thật (LLM_PROVIDER + key)".

### [4] Test
`tests/test_openai_compat.py` dùng `httpx.MockTransport` (không gọi mạng), ghi lại body gửi đi:
1. Body: có `system` đầu, `model`, `tools[].function.parameters` không còn khoá `$…`, `tool_choice="auto"` (kể cả `require_tool=True`), `reasoning_effort="none"`.
2. `require_tool=True`, lần 1 model trả chữ không `tool_calls` → provider gọi lần 2 có message nhắc, trả `tool_calls` của lần 2; lần 2 vẫn chữ → trả chữ, đúng 2 request. `require_tool=False` → chỉ 1 request.
3. Ảnh → phần `image_url` dạng `data:image/jpeg;base64,…`.
4. Vòng công cụ: lượt 1 model trả `tool_calls` + `reasoning_content`; đưa `Message(role="assistant", raw=c.raw)` +
   `Message(role="tool", …)` vào lượt 2 → body lượt 2 có nguyên `reasoning_content`, message `tool` có đúng `tool_call_id`.
5. `arguments` sai JSON → `LLMError(retryable=True)`.
6. 503 rồi 200 → thành công sau 1 lần thử lại (monkeypatch `time.sleep` để test nhanh); 401 → `LLMError` có "LLM_GATEWAY_API_KEY", **không chứa key**.
7. Thiếu key / thiếu base URL → `LLMError` rõ tên biến.

`tests/test_factory.py`: `gateway` + model hợp lệ → `OpenAICompatProvider` đúng model; model lạ → `ValueError`;
`is_configured` đúng 3 nhà cung cấp.

Chạy `uv run pytest` (service assistant) xanh.

### [5] Mặc định cổng vibi.top + docs
- `.env.example`: khối mới (giữ Gemini làm phương án dự phòng):
  ```
  # Não LLM: gateway (mặc định, cổng kiểu OpenAI) | gemini | fake (test). Đổi model = sửa LLM_MODEL.
  LLM_PROVIDER=gateway
  # deepseek-v4.1-flash (mặc định) | claude-haiku-5-5 (nhanh, rẻ) | gpt-6-luna. Gemini: gemini-3.5-flash-lite
  LLM_MODEL=deepseek-v4.1-flash
  # none = tắt suy nghĩ (khuyên dùng cho trợ lý); low|high|max = bật, chậm hơn
  LLM_REASONING_EFFORT=none
  # Key + base URL KHÔNG để ở đây: LLM_GATEWAY_API_KEY, LLM_GATEWAY_BASE_URL trong .secrets/local.env
  ```
- `config.py`: mặc định `llm_provider="gateway"`, `llm_model="deepseek-v4.1-flash"`.
- ADR mới `docs/04-decisions/0016-llm-gateway-openai-compatible.md` (theo `docs/templates/adr.md`): "Bổ sung ADR-0010" — chuyển
  não mặc định sang cổng OpenAI-compatible vibi.top (bảng đo 3 model ở mục 3); lý do (key mới, quota Gemini free 20 request/ngày); lớp chung
  `OpenAICompatProvider`; luôn `tool_choice=auto` + nhắc 1 lần (bảng đo cổng vibi.top); đổi model bằng `LLM_MODEL`; Gemini giữ làm dự phòng.
  Thêm dòng vào bảng `docs/04-decisions/README.md`.
- `docs/03-services/assistant.md`: mục "Thay não" thêm `llm/openai_compat.py`, bảng biến (`LLM_PROVIDER`, `LLM_MODEL`,
  `LLM_GATEWAY_*`, `LLM_REASONING_EFFORT`), cách đổi model, `/health.configured`; dòng "Chạy:" đổi `GEMINI_API_KEY` thành "key của nhà cung cấp".
- `docs/setup/local-environment.md`: `.secrets/local.env` cần `LLM_GATEWAY_API_KEY`, `LLM_GATEWAY_BASE_URL` (không ghi giá trị).

### [6] Chạy thật trên máy hung (không commit file bí mật)
`.secrets/local.env` đang có `DEEPSEEK_API_KEY` + `DEEPSEEK_BASE_URL` (hung dán 19/12): **đổi tên 2 dòng** thành
`LLM_GATEWAY_API_KEY` + `LLM_GATEWAY_BASE_URL`, giữ nguyên giá trị, sửa comment phía trên cho đúng (file gitignore, không commit,
không in giá trị ra màn hình). Thiếu thì **dừng, hỏi**.
1. Sửa `services/assistant/.env` (gitignore, không commit): `LLM_PROVIDER=gateway`, `LLM_MODEL=deepseek-v4.1-flash`, thêm `LLM_REASONING_EFFORT=none`.
2. Nạp `.secrets/local.env` vào biến môi trường phiên (như `dev.ps1`), bật estimator, chạy `uv run pytest -m live -s`
   lần lượt với `LLM_MODEL=claude-haiku-5-5` và `deepseek-v4.1-flash` (đặt biến môi trường, không sửa code).
3. Thử thêm 1 lượt **có ảnh** (ảnh phòng bất kỳ) qua `/chat` để biết cổng có nhận ảnh không. Cổng từ chối ảnh → **không vá**, ghi vào báo cáo (câu hỏi mở).
4. Ghi vào báo cáo: thời gian mỗi lượt (hỏi / gợi ý) cho 2 model, `usage` token, model trả `review` có `items` hợp lệ không.
   Không dán key / base URL đầy đủ vào báo cáo.

## 5. Test bắt buộc
Bước [4] (`uv run pytest` của assistant xanh), `uv run ruff check` sạch, bước [6] live 2 model.
Chỉ sửa 1 service → không cần `test-all`.

## 6. Docs
ADR-0016 + README ADR, `docs/03-services/assistant.md`, `docs/setup/local-environment.md`, `.env.example` (đều ở bước [5]).

## 7. Tiêu chí xong
- [ ] `LLM_PROVIDER=gateway` + `LLM_MODEL=claude-haiku-5-5` hoặc `deepseek-v4.1-flash`: chat gợi ý vật liệu chạy, `/health` báo đúng model, `configured: true`.
- [ ] Đổi model chỉ sửa 1 dòng `LLM_MODEL`; tên model sai báo lỗi ngay khi gọi.
- [ ] `LLM_PROVIDER=gemini` vẫn chạy như cũ (test cũ xanh).
- [ ] Không gửi `tool_choice=required` / chỉ định tên; model trả chữ thì provider nhắc 1 lần.
- [ ] Bật thinking (`LLM_REASONING_EFFORT=high`) không lỗi 400 (gửi lại `reasoning_content`).
- [ ] Không key / base URL nào trong git, log, báo cáo.
- [ ] Test mới + cũ xanh, ruff sạch; báo cáo có số đo thời gian 2 model và kết quả thử ảnh.

## 8. Ngoài phạm vi
Đổi prompt cho hợp từng model (làm sau nếu số đo bước [6] cho thấy cần); chọn model theo từng lượt / từ app; stream
câu trả lời; bộ sinh ảnh (`ImageGenerator`); sửa gateway / app.

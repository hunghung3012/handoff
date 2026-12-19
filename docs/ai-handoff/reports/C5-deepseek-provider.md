# Báo cáo: Đổi não trợ lý AI sang cổng LLM vibi.top (C5-deepseek-provider)
Nhánh: feat/C5-llm-gateway (đã push, chưa merge) · Base: 2f5d098

## Commit theo bước
- [1] 9594252 refactor(C5): [1] tách clean_schema dùng chung cho các nhà cung cấp LLM
- [2] 956b8da feat(C5): [2] OpenAICompatProvider gọi cổng kiểu OpenAI Chat Completions
- [3] 85d5fdc feat(C5): [3] cấu hình LLM_PROVIDER=gateway, kiểm tên model, is_configured cho /health và test live
- [4] b320a1a test(C5): [4] test OpenAICompatProvider (MockTransport) và factory
- [5] e668b16 docs(C5): [5] mặc định cổng vibi.top + deepseek-v4.1-flash, ADR-0016, cập nhật docs assistant và máy dev
- [6] không commit (chỉ sửa file gitignore: `.secrets/local.env` đổi tên 2 dòng `DEEPSEEK_*` → `LLM_GATEWAY_API_KEY` /
  `LLM_GATEWAY_BASE_URL`, giữ giá trị, thêm comment; `services/assistant/.env` → `LLM_PROVIDER=gateway`,
  `LLM_MODEL=deepseek-v4.1-flash`, `LLM_REASONING_EFFORT=none`).

## Test
Test đã chạy: `cd services/assistant && uv run pytest` → xanh (40 test, 1 live bỏ qua) · `uv run ruff check`: sạch.
Live: `uv run pytest -m live -s` chạy được với cả 2 model (lượt 1 trả `gather`, model `gateway:<model>`); lần đầu đỏ vì
console Windows cp1252 không in được tiếng Việt ở `print` (lỗi môi trường, không phải code) → chạy lại với
`PYTHONIOENCODING=utf-8`. Đo chi tiết bằng script tạm (không commit) gọi `POST /chat` qua TestClient, estimator thật
(catalog db), cùng yêu cầu như bảng đo trong kế hoạch, lượt 2 "đồng ý lựa chọn phổ biến, gợi ý luôn".

| Model | Lượt | Thời gian | Lần gọi LLM (công cụ) | Token vào / ra | Kết quả |
|---|---|---|---|---|---|
| claude-haiku-5-5 | T1 hỏi | 28,1 s | 8 (7 lần tra catalog + reply; **3 lần nhắc gọi công cụ**) | 142 071 / 1 191 | `gather`, 4 câu hỏi |
| claude-haiku-5-5 | T2 gợi ý | 36,1 s | 7 (tra catalog + reply) | 144 307 / 2 547 | `review`, 3 dòng, mã hợp lệ, 0 bị loại |
| claude-haiku-5-5 | ảnh | **lỗi** | — | — | ReadTimeout sau 3 lần × 120 s (thử 2 phiên) → 503 |
| deepseek-v4.1-flash | T1 hỏi | 10,3 s | 1 (reply) | 9 495 / 730 | `gather`, 4 câu hỏi |
| deepseek-v4.1-flash | T2 gợi ý | 139,1 s | 4 (3 vòng tra, mỗi vòng 2–3 lệnh song song + reply; 20,7 / 13,1 / 44,9 / 52,0 s) | 46 954 / 3 501 | `review`, 3 dòng, mã hợp lệ, 0 bị loại |
| deepseek-v4.1-flash | ảnh | 9,5 s | 1 (reply) | 9 793 / 883 | nhận ảnh, mô tả đúng màu tường / sàn / mảng xanh |
| deepseek-v4.1-flash, `LLM_REASONING_EFFORT=high` | T1 / T2 | 32,9 s / 139,1 s | 1 / 3 | 9 520 / 5 573 · 32 356 / 3 234 | không lỗi 400 (gửi lại `reasoning_content` qua vòng công cụ), `review` 3 dòng hợp lệ |

Nhận xét: Haiku tra catalog rất nhiều lần (bỏ qua `catalog_shortlist`), ~15 lần token đầu vào so với DeepSeek mỗi lượt,
và hay trả chữ không gọi công cụ (3 lần nhắc ở T1, lần nhắc đều thành công). DeepSeek không cần nhắc lần nào.
Lượt gợi ý của DeepSeek chậm (139 s, có lần gọi 52 s) — gần mức `LLM_TIMEOUT_S=120` cho 1 lần gọi.

## Tiêu chí xong
- [x] `LLM_PROVIDER=gateway` + `claude-haiku-5-5` / `deepseek-v4.1-flash`: chat gợi ý vật liệu chạy, `/health` báo đúng model, `configured: true`.
- [x] Đổi model chỉ sửa 1 dòng `LLM_MODEL`; tên sai → `ValueError` khi tạo provider (test_factory).
- [x] `LLM_PROVIDER=gemini` vẫn chạy như cũ (test cũ xanh; không gọi live Gemini).
- [x] Không gửi `tool_choice=required` / chỉ định tên; model trả chữ thì provider nhắc 1 lần (test + thấy thật ở Haiku).
- [x] `LLM_REASONING_EFFORT=high` không lỗi 400.
- [x] Không key / base URL nào trong git, log, báo cáo (lỗi HTTP che key nếu cổng lặp lại nó; có test).
- [x] Test mới + cũ xanh, ruff sạch; có số đo 2 model và kết quả thử ảnh.

## Lệch kế hoạch
- [2] Thêm 524 vào danh sách HTTP thử lại (429/500/502/503/504/524) — kế hoạch ghi 503/524 "sau 3 lần" nên 524 phải được thử lại.
- [2] `__init__` có thêm tham số `env_prefix` (mặc định `LLM_GATEWAY`) như kế hoạch mô tả ở phần lỗi thiếu key (chữ ký mẫu chưa ghi).

## Câu hỏi còn mở
- Haiku + ảnh qua cổng: 2 phiên đều ReadTimeout (log cổng của hung cũng ghi 524 "quá 2 phút" cho Haiku). DeepSeek nhận ảnh tốt.
  Không vá; nếu cần Haiku làm dự phòng cho lượt có ảnh thì phải hỏi bên cổng.
- Lượt gợi ý của DeepSeek 139 s (cả mức none lẫn high): app có chịu được không (timeout phía gateway Node / Flutter)?
  Có thể cần giảm số vòng tra hoặc chỉnh prompt (ngoài phạm vi, mục 8 kế hoạch).
- File kế hoạch `docs/ai-handoff/plans/C5-deepseek-provider.md` đang untracked trên máy, chưa commit vào nhánh này.

## Review
Đã duyệt (AI kiến trúc, 20/12/2026), merge `--no-ff` vào `main`.
- [1] `clean_schema` tách nguyên logic, `gemini.py` chỉ đổi import. Đúng.
- [2] `openai_compat.py`: luôn `tool_choice="auto"` (không `required` / chỉ định tên); `require_tool=True` không có `tool_calls`
  → nhắc đúng 1 lần (raw assistant + message user `NUDGE`), không parse JSON trong `content`; message `tool` có `tool_call_id`;
  raw assistant gửi lại nguyên văn (giữ `reasoning_content`); thử lại 429/500/502/503/504/524 rồi `LLMError`; key không vào
  lỗi / log (che cả khi cổng lặp lại key). Lệch 524 + `env_prefix` hợp lý, chấp nhận.
- [3] `LLM_PROVIDER` gateway|gemini|fake, kiểm `LLM_MODEL` ∈ `LLM_GATEWAY_MODELS`, `is_configured` cho `/health` + test live.
  Gemini không đổi. `agent.py`, `import_agent.py`, `prompts/`, gateway, app không bị sửa.
- [4] Test đủ 7 nhóm kế hoạch + factory. `uv run pytest`: 40 passed (1 live bỏ chọn); `uv run ruff check`: sạch (không chạy lại live).
- [5] ADR-0016 + README ADR, `assistant.md`, `local-environment.md`, `.env.example` đúng.
- Bí mật: không key / base URL đầy đủ trong nhánh (chỉ tên miền trong docs, key giả `sk-test-…` trong test); `.env` / `.secrets` không track.
  File kế hoạch có base URL đầy đủ → đã che trước khi commit ([plan]).
- Câu hỏi mở (Haiku + ảnh timeout; lượt gợi ý DeepSeek ~139 s so với timeout gateway/app) để việc sau.

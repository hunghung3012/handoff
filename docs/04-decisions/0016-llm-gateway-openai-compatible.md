# ADR-0016: Não trợ lý AI mặc định qua cổng OpenAI-compatible (bổ sung ADR-0010)

- Trạng thái: Đã chốt
- Ngày: 2026-12-19

## Bối cảnh
ADR-0010 đặt não LLM sau interface `LLMProvider`, cài Gemini. Gemini free tier chỉ ~20 request/ngày cho flash, không đủ
cho chat gợi ý vật liệu (C5) + nhập vật liệu qua AI (C6, ADR-0013). hung có key mới của cổng trung gian vibi.top (new-api),
gọi kiểu OpenAI `/v1/chat/completions`, key cho 3 model: `claude-haiku-5-5`, `deepseek-v4.1-flash`, `gpt-6-luna`
(cùng giá ~$0,1 / $0,5 mỗi triệu token).

Đo thật qua cổng (19/12/2026, deepseek-v4.1-flash):
- `tool_choice: "required"` hoặc chỉ định tên công cụ → 200 nhưng `tool_calls` rỗng, lời gọi bị nhét thành chữ JSON trong `content`.
- `tool_choice: "auto"` + `reasoning_effort` none / low / high → `tool_calls` chuẩn (~2–5 s); `high` có `reasoning_content`.
- Ảnh `image_url` base64 → nhận được.

So 3 model (cùng yêu cầu lát gạch phòng khách + WC, catalog giả 6 mã, `auto`, `reasoning_effort=none`, 2 lần mỗi model):
| Model | Thời gian / lượt | Kết quả |
|---|---|---|
| `claude-haiku-5-5` | 11–14 s | 2/2 `review`, đủ 6 dòng, không bịa mã; tiếng Việt hay sai chính tả, lộ lời hệ thống |
| `deepseek-v4.1-flash` | 18–23 s (có lượt tới 64 s) | 2/2 `review`, đủ 6 dòng, không bịa mã; tiếng Việt chuẩn, giải thích lý do |
| `gpt-6-luna` | 8–16 s | 2/2 hỏi lại dù đủ thông tin, 1 lần không gửi danh sách |

## Quyết định
- Thêm lớp chung `OpenAICompatProvider` (`llm/openai_compat.py`, REST bằng `httpx`, không thêm SDK) cho mọi cổng
  kiểu OpenAI; cổng vibi.top là cấu hình `LLM_PROVIDER=gateway` (key + base URL ở `.secrets/local.env`:
  `LLM_GATEWAY_API_KEY`, `LLM_GATEWAY_BASE_URL`).
- Mặc định `LLM_MODEL=deepseek-v4.1-flash` (chất lượng chữ là thứ người dùng thấy), dự phòng `claude-haiku-5-5`.
  Đổi model = sửa 1 dòng `LLM_MODEL`; tên phải có trong `LLM_GATEWAY_MODELS`, sai → lỗi ngay khi tạo provider.
- Luôn gửi `tool_choice=auto`, không bao giờ `required` / chỉ định tên. Hợp đồng `require_tool` giữ trong provider:
  model trả chữ → nhắc 1 lần "gọi đúng 1 công cụ"; vẫn chữ → trả chữ (agent coi là lời nhắn). Không parse JSON trong chữ.
- `LLM_REASONING_EFFORT=none` mặc định; bật suy nghĩ thì provider gửi lại nguyên văn message của model (giữ `reasoning_content`).
- Gemini giữ làm phương án dự phòng (`LLM_PROVIDER=gemini`), không đổi.

## Các lựa chọn đã cân nhắc
- SDK `openai`: thêm thư viện cho 1 endpoint REST; `httpx` đã có và cùng kiểu `gemini.py`.
- Mỗi hãng 1 lớp (DeepSeek, Claude, GPT): cả 3 đi qua cùng 1 cổng, cùng định dạng → trùng code.
- `tool_choice=required`: hỏng qua cổng (bảng đo trên); DeepSeek gốc cũng từ chối `required` khi đang suy nghĩ.
- Đọc JSON trong `content` thành lời gọi công cụ: vá kiểu chữa cháy (luật 9), dễ hiểu sai.

## Hệ quả
- Prompt, agent, gateway, app không đổi; mỗi câu trả lời vẫn ghi `model` (vd. `gateway:deepseek-v4.1-flash`).
- DeepSeek chậm hơn Haiku (18–64 s/lượt): app vẫn hiện "đang trả lời"; `LLM_TIMEOUT_S` mặc định nâng lên 120 s.
- Phụ thuộc cổng trung gian: cổng lỗi (503/524) thì báo "đổi LLM_MODEL" hoặc quay về Gemini bằng `.env`.

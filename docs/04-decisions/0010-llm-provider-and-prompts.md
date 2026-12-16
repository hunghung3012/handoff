# ADR-0010: Trợ lý AI là service riêng, não LLM sau interface, prompt là dữ liệu có version

- Trạng thái: Đã chốt (2026-12-16).

## Bối cảnh
C5 (chat AI gợi ý vật liệu). App cũ gọi Gemini thẳng từ Flutter (key nằm trong app, đã từng lộ), prompt viết cứng trong
code, AI tự bịa vật liệu và giá. hung muốn "thay não" dễ (giữ prompt + khung), tạm dùng Gemini.

## Quyết định
- `services/assistant` (Python, FastAPI, cổng 8003), chỉ nhận request có `X-Internal-Key` từ gateway. Không lưu trạng thái.
- Não: interface `LLMProvider` (function calling trung lập). Cài `GeminiProvider` (REST). Chọn bằng `LLM_PROVIDER` +
  `LLM_MODEL` (ghim phiên bản, không dùng `*-latest`). Key ở `.secrets/local.env` / biến môi trường.
- Prompt nằm trong `services/assistant/prompts/` (Markdown + JSON schema), `manifest.json` có version; mỗi câu trả lời
  lưu `prompt_version` + `model`.
- AI chỉ chọn vật liệu qua công cụ tra catalog (estimator); server kiểm lại từng mã. AI không ra số tiền (luật 4);
  thợ xem / sửa / xác nhận trước khi áp vào dự toán (luật 5). Hội thoại + danh sách lưu ở gateway (Postgres).
- Ảnh minh hoạ qua interface `ImageGenerator`; tạm ảnh giữ chỗ.

## Hệ quả
- Đổi nhà cung cấp = 1 lớp mới, không sửa prompt / gateway / app.
- Chậm và có quota (free tier Gemini 20 request/ngày cho flash): app hiện "đang trả lời", lỗi quota báo rõ.
- Chất lượng gợi ý bị giới hạn bởi catalog (chỉ công bố giá Sở XD): thiếu loại nào thì AI phải nói thẳng.

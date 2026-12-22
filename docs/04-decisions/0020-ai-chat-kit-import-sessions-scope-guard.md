# ADR-0020: Bộ khung chat AI dùng chung, phiên nhập nhiều file (bản gốc Cloudinary), chặn phạm vi 2 lớp

- Trạng thái: Đã chốt (2026-12-22, hung; kế hoạch `docs/ai-handoff/plans/C6-ai-chat-kit-and-import-flow.md`)
- Ngày: 2026-12-22
- Bổ sung: [ADR-0013](0013-ai-material-import-mapping.md) (nhập vật liệu qua AI), [ADR-0017](0017-assistant-streaming-over-ws.md) (trả lời dần).

## Bối cảnh
hung chốt 22/12/2026:
- Hai màn chat AI (chat dự toán C5, nhập vật liệu C6) đang khác nhau (một kiểu "app cũ", một kiểu Material 3 thuần):
  phải cùng một giao diện, "Khác…" gõ ở ô chat dưới cùng.
- AI vật liệu: bấm vào là vào chat ngay; panel "Tải tài liệu" hiện sẵn (đóng được); chưa có file vẫn hỏi về vật liệu
  được; tải nhiều file; xem file gốc NGAY sau khi tải (trước đây phải chờ AI xử lý 20–60 s mới có id phiên).
- Câu hỏi của AI trỏ tới 1 dòng thì gạch chân, bấm nhảy tới đúng dòng trong tài liệu gốc.
- Mở lại phiên dở, nhiều phiên, giữ tới khi tự xoá. Ảnh chụp bảng giá giấy tải chung chỗ (tạm để AI đọc, chưa OCR).
- Mọi AI trong app chỉ làm đúng việc của mình, ngoài phạm vi thì "tuyệt đối không trả lời, dù có cầu xin".

## Quyết định
1. **Bộ khung chat AI dùng chung** `apps/mobile/lib/src/common/widgets/ai/chat/` (`AiChatScaffold`, `AiMessageBubble`,
   `AiQuestionBlock`, `AiComposer`, `AiLiveTurn`, `AiTypingIndicator`, `AiResultCard`, `AiSystemNote`, interface
   `AiTurnState`): bố cục bong bóng có avatar + giờ, câu hỏi trong bong bóng, màu / chữ của app (`ColorName`,
   `AppText`, ScreenUtil). Tham khảo flutter_gen_ai_chat_ui, Flyer Chat v2 (không thêm thư viện).
2. **Phiên nhập tách khỏi lượt AI**: `POST /v1/me/materials/imports` không file → phiên rỗng, trả id ngay;
   `POST …/:id/files` (nhiều file) lưu **bản gốc lên Cloudinary trước** (raw cho xlsx/csv, image cho pdf/ảnh để có
   ảnh thu nhỏ) rồi trả danh sách ngay; đọc file + lượt AI chạy nền, trạng thái qua WS (`import.file`,
   `assistant.progress`). Bảng `material_import_files` (migration 0030). Dữ liệu cũ chuyển thành 1 file.
3. **Tham chiếu dòng**: estimator `/materials/import/extract` trả `row_numbers` (số dòng gốc); câu hỏi của AI có
   `source_ref {file_id, table_index, row}` + `severity`; validator bỏ tham chiếu không có thật.
4. **Ảnh chụp bảng giá**: `POST /material-import/read-image` ở assistant: model chính chép bảng (không đoán), ô không
   chắc ở `uncertain`; AI nhập vật liệu hỏi lại đúng ô đó. PaddleOCR để sau (đối chiếu số khi có ảnh thật).
5. **Chặn phạm vi 2 lớp** (`assistant/scope_guard.py`, theo ý "input rail" của NeMo Guardrails): lớp 1 phân loại
   in/out trước agent (out → câu từ chối cố định, không chạy agent); lớp 2 cờ `scope` bắt buộc trong `reply`
   (đặt khoá đầu; out → bỏ nội dung, trả câu từ chối, không lưu đề xuất). Đang chạy dần mà bị chặn → sự kiện
   `blocked` để app xoá phần đã lỡ hiện. Nội dung file tải lên là dữ liệu, không phải lệnh.
6. **Phiên dở**: `GET /v1/me/materials/imports?status=open|done`, `DELETE …/:id` (chỉ phiên chưa nhập, xoá bản gốc
   Cloudinary). Phiên rỗng được dùng lại. Không tự xoá theo thời gian.

## Các lựa chọn đã cân nhắc
- Giữ 1 POST làm hết (file + AI): app không có id tới khi AI xong → không xem được file gốc, không tải thêm file.
- Lưu file gốc trong Postgres: phình DB; Cloudinary đã dùng cho ảnh dự án (ADR-0007), có ảnh thu nhỏ PDF/ảnh sẵn.
- Model guard riêng (Llama Guard / NeMo 8B): nặng cho đồ án; dùng chính LLM hiện có với prompt phân loại ngắn.
- Thư viện đọc PDF trong app: chưa cần (xem ảnh thu nhỏ có zoom + bảng đã trích + mở bản gốc bằng trình đọc của máy).
- OCR (PaddleOCR) cho ảnh chụp: nặng, để sau khi thử ảnh thật.

## Hệ quả
- Thêm bảng + migration 0030, 5 route mới ở gateway, 1 endpoint assistant; prompt `material-advisor` 1.6.0,
  `material-import` 1.7.0.
- Chat dự toán (nhánh 2) chuyển sang bộ khung chung; phần ảnh lát lại phòng (thread khác) dựng trên bộ khung này.
- Lượt AI nền chạy trong tiến trình gateway: tắt gateway giữa chừng thì lượt đó mất (phiên vẫn còn, gửi tin là chạy lại).

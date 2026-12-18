# Quản lý vật liệu + nhập từ file (số 12–13)

Tab **Vật tư** của thợ gọi API gateway. Lối vào `/dev/materials` chuyển về tab này. Thiết kế nhập file: [ADR-0013](../../04-decisions/0013-ai-material-import-mapping.md).

## Màn hình
- **Của tôi** mặc định: tìm, lọc nhóm, lọc giá quá 90 ngày. Chạm vật liệu để xem chi tiết, lịch sử giá và dự toán đang dùng.
  Nút **Thêm** mở các cách thêm tay, nhập file theo mẫu, nhập qua AI và chuyển sang Cửa hàng.
- **Sở XD**: tìm và lọc công bố giá; thêm vào Của tôi bằng giá máy chủ. Sản phẩm chưa quy đổi được giá có nút thêm bị vô hiệu hóa kèm lý do.
- **Cửa hàng**: tìm và lưu đại lý trong mục Cửa hàng của tab Vật tư.
- Các cách nhập file
  - **Tài liệu theo mẫu**: tải file mẫu `.xlsx` (tiêu đề cột cố định + sheet nhóm, cột Nhóm chọn từ danh sách).
    File Excel / CSV / PDF có chữ đúng tiêu đề. Sai → hộp lỗi theo dòng / cột, không nhập dòng nào.
  - **Import qua AI**: file báo giá bất kỳ → khung chat: AI tóm tắt cách hiểu file và **lượt nào cũng dựng bảng**
    (đoán tốt nhất), hỏi chỗ thiếu. Lựa chọn nằm **ngay dưới từng câu hỏi** trong bong bóng (chọn 1, bấm lại = bỏ) +
    chip "Khác…" để gõ câu trả lời riêng ở ô dưới; "Gửi trả lời (x/y)" gửi 1 tin, mỗi câu 1 dòng `câu hỏi → trả lời`.
    Người dùng cũng gõ tự do được (điền giá, lấy giá Sở XD, đổi nhóm, bỏ dòng, ghi nhà cung cấp…). Dải trên cùng hiện
    "x/y dòng nhập được", bấm xem bảng bất cứ lúc nào; chưa dựng được bảng thì có nút "Xem file gốc".
    AI chỉ báo sẵn sàng khi có ít nhất 1 dòng nhập được → "Xem bảng & nhập".
  - **File gốc** (cả 2 cách): các bảng đọc được từ file, mỗi sheet / bảng PDF 1 tab, số dòng R1, R2… đúng như AI thấy.
  - **Bảng xem trước** (chung 2 cách): ô AI điền tô vàng, dòng lỗi tô đỏ + lý do, bỏ chọn dòng, "Nhập N vật liệu".

## Giới hạn
Excel `.xlsx`, CSV, PDF có chữ; ≤ 10 MB, ≤ 300 dòng, ≤ 10 trang. `.xls` cũ: lưu lại thành `.xlsx`. PDF scan: chưa OCR.
Đơn vị theo nhóm: gạch, thạch cao m2; sơn lít; bột bả, xi măng, keo kg. Giá đồng / đơn vị nhóm, chưa VAT.

## API
- Gateway: `GET /v1/me/materials/import-template.xlsx`, `POST /v1/me/materials/imports` (multipart `mode` + `file`),
  `GET /v1/me/materials/imports/{id}` (có `hasSource`), `GET …/{id}/source` (file gốc: `{kind, truncated, sheets[]}`),
  `POST …/{id}/messages {text}`, `POST …/{id}/commit {skipRefs[]}`. `ready` chỉ true khi có dòng nhập được.
- Estimator: `GET /materials/import/template`, `POST /materials/import/parse | extract | apply`.
- Assistant: `POST /material-import/chat`, prompt `services/assistant/prompts/material_import/` (manifest có version,
  hiện 1.3.1: lượt nào cũng có `mappings`; thiếu thì code nhắc 1 lần, vẫn thiếu thì không `ready`).

## Test
- Estimator `tests/test_material_import.py`: mẫu (Excel, CSV, PDF), lỗi dòng / cột, trùng, giới hạn, ghép cột AI + kiểm nguồn giá.
- Assistant `tests/test_import_agent.py`: prompt có version, loại ghép cột / ô sửa sai, gộp trạng thái, tra giá Sở XD.
- Gateway `test/material-imports.test.ts` (cả Postgres): thuộc tính mới, mẫu, lỗi, AI 2 lượt, nhập / cập nhật / chống nhập lại.
- Flutter `test/materials_manager_test.dart`: 2 tab, hộp lỗi mẫu, chat AI → bảng → nhập.
- Chạy thật 17/12/2026 (gemini-3.5-flash-lite, prompt 1.1.0): báo giá đại lý 5 dòng (gạch m2 + sơn theo thùng, 1 dòng
  thiếu giá) → lượt 1 hỏi đúng 3 vấn đề; người dùng báo giá sơn theo lít + lấy giá Sở XD → 5/5 dòng nhập được.

## File mẫu thử
Bộ 23 file mẫu (nhóm T đúng mẫu, nhóm E báo lỗi, nhóm A cho AI) nằm ở [data/samples/material-import/README.md](../../../data/samples/material-import/README.md).
Sinh lại toàn bộ bằng lệnh: `cd services/estimator && uv run python scripts/make_import_samples.py`.

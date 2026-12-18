# Quản lý vật liệu + nhập từ file (số 12–13)

Trang thử: app Flutter route **`/dev/materials`** (chưa gắn menu), gọi API thật. Thiết kế: [ADR-0013](../../04-decisions/0013-ai-material-import-mapping.md).

## Màn hình
- Tab **Sở Xây dựng**: công bố giá Sở XD Hà Nội, tìm + lọc nhóm, chỉ xem (bấm xem chi tiết nguồn).
- Tab **Của tôi**: vật liệu của thợ (ảnh, mã SP, hãng, quy cách, màu, xuất xứ, nhà cung cấp, ngày báo giá, ghi chú;
  trống = không hiện), nhãn nguồn giá + cách nhập; thêm / sửa / xoá / đổi ảnh; nút **Import**:
  - **Tài liệu theo mẫu**: tải file mẫu `.xlsx` (tiêu đề cột cố định + sheet nhóm, cột Nhóm chọn từ danh sách).
    File Excel / CSV / PDF có chữ đúng tiêu đề. Sai → hộp lỗi theo dòng / cột, không nhập dòng nào.
  - **Import qua AI**: file báo giá bất kỳ → khung chat: AI tóm tắt cách hiểu file, hỏi chỗ thiếu (nút trả lời nhanh),
    người dùng trả lời / yêu cầu (điền giá, lấy giá Sở XD, đổi nhóm, bỏ dòng, ghi nhà cung cấp…). Dải trên cùng hiện
    "x/y dòng nhập được", bấm xem bảng bất cứ lúc nào. AI báo sẵn sàng → "Xem bảng & nhập".
  - **Bảng xem trước** (chung 2 cách): ô AI điền tô vàng, dòng lỗi tô đỏ + lý do, bỏ chọn dòng, "Nhập N vật liệu".

## Giới hạn
Excel `.xlsx`, CSV, PDF có chữ; ≤ 10 MB, ≤ 300 dòng, ≤ 10 trang. `.xls` cũ: lưu lại thành `.xlsx`. PDF scan: chưa OCR.
Đơn vị theo nhóm: gạch, thạch cao m2; sơn lít; bột bả, xi măng, keo kg. Giá đồng / đơn vị nhóm, chưa VAT.

## API
- Gateway: `GET /v1/me/materials/import-template.xlsx`, `POST /v1/me/materials/imports` (multipart `mode` + `file`),
  `GET /v1/me/materials/imports/{id}`, `POST …/{id}/messages {text}`, `POST …/{id}/commit {skipRefs[]}`.
- Estimator: `GET /materials/import/template`, `POST /materials/import/parse | extract | apply`.
- Assistant: `POST /material-import/chat`, prompt `services/assistant/prompts/material_import/` (manifest có version).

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

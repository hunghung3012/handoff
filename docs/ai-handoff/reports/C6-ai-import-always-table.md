# Báo cáo: Nhập vật liệu qua AI — luôn có bảng, xem được file gốc
Nhánh: `fix/C6-ai-import-always-table` · Base: `c6a8332`
Bước [1]–[4] do AI code làm; hết token giữa chừng nên AI kiến trúc làm tiếp [5], [6] và 2 commit `[review]`.

## Commit theo bước
- feat(C6): [1] prompt material-import 1.3.0 lượt nào cũng có bảng `d965188`
- fix(C6): [2] nhắc 1 lần khi thiếu mappings và chặn ready khi không có bảng `e8691fe`
- feat(C6): [3] lưu file gốc cho cả 2 cách nhập, API /source và chặn ready khi 0 dòng ok `685dbd8`
- feat(C6): [4] màn File gốc và nút xem file gốc ở chat AI + xem trước `54da2c2`
- feat(C6): [5] trả lời ngay dưới từng câu hỏi, nút Khác… gõ ở ô dưới, Gửi trả lời một lần `85f0b2f`
- docs(C6): [6] spec nhập vật liệu, assistant.md, openapi: file gốc, prompt 1.3.0, trả lời dưới câu hỏi `4b66a26`
- fix(C6): [review] đọc giá kèm đơn vị tiền (185.000đ, VNĐ, ₫); gán nhóm theo tên khi AI bỏ sót `4c97a45`
- fix(C6): [review] prompt material-import 1.3.1: bắt buộc gán nhóm khi tên rõ, mỗi dòng mơ hồ 1 câu hỏi `5a91f78`

## Test
test-all xanh (estimator, vision, assistant, gateway + gateway Postgres, mobile 111 test); flutter analyze, pnpm typecheck,
ruff sạch.

## Chạy thật (Gemini `gemini-3.5-flash-lite`, lượt đầu, assistant + estimator của nhánh)
| File | Trước | Sau (prompt 1.3.1 + sửa estimator) |
|---|---|---|
| A04-thieu-nhom-mo-ho.csv | Không có bảng, chỉ 1 câu hỏi đơn vị | Bảng 6 dòng, 2 dòng nhập được (Tấm 9mm → thạch cao, Xi PCB40 → xi măng); hỏi nhóm 4 dòng mơ hồ + đơn vị giá bao / thùng |
| A01-bao-gia-dai-ly-gach-son.xlsx | Không có bảng | Bảng 8 dòng; giá "185.000đ" đọc được; 5 dòng có nhóm theo tên; còn lại báo đúng: quy đổi hộp / thùng / lon, 1 dòng thiếu giá, 3 dòng gạch chưa rõ nhóm |

## Tiêu chí xong
- [x] Prompt 1.3.x; lượt đầu thiếu mappings → nhắc đúng 1 lần (test).
- [x] Không có mappings / không dòng nào nhập được → `ready` false (assistant + gateway, test).
- [x] `GET …/imports/:id/source` cho cả 2 cách nhập; người khác 404.
- [x] Chat AI: chưa có bảng vẫn bấm "Xem file gốc"; màn xem trước có "File gốc".
- [x] Lựa chọn ngay dưới từng câu hỏi, "Khác…" gõ ở ô dưới, "Gửi trả lời" gửi 1 tin `câu → trả lời` mỗi dòng.
- [x] Đã chạy thật A04, A01 (bảng trên).

## Lệch kế hoạch
- [4] thêm stub `importSource` vào `test/material_picker_test.dart` (fake implements CatalogRepository), hung đồng ý.
- [review] sửa estimator ngoài phạm vi: `_price` bỏ đơn vị tiền (`đ`, `VNĐ`, `₫`, `đồng`); `apply_mapping` gán nhóm
  khi tên vật liệu chứa nguyên tên nhóm mà AI chưa gán (tô vàng + ghi chú "lấy theo tên vật liệu"). Lý do: chạy thật A01.
- [review] prompt lên 1.3.1: bắt buộc gán nhóm khi tên rõ; mỗi dòng mơ hồ 1 câu hỏi, lựa chọn là tên nhóm cụ thể.

## Câu hỏi còn mở
- Model flash-lite vẫn hay gộp nhiều dòng mơ hồ vào 1 câu hỏi (lựa chọn là cả danh sách nhóm) dù prompt cấm.
  Nếu còn gặp nhiều: cân nhắc dùng `gemini-3.5-flash` cho riêng luồng nhập, hoặc kiểm ở code (tách câu hỏi).

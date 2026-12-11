# Lộ trình

| Giai đoạn | Mục tiêu | Mã nghiệp vụ | Xong khi |
|---|---|---|---|
| 0. Khung | Monorepo chạy được, docs, CI | – | 3 service + app chạy, test xanh ✅ |
| 1. Khách + dự án | Thợ tạo khách, dự án; khách chấp nhận lời mời | A1–A7, B1, E4 | Demo 2 tài khoản trên web |
| 2. Dự toán | Engine định mức đủ sàn/tường/trần, bảng giá thật | D1–D5, C1 | Golden test cho 10 mã định mức |
| 3. Đo phòng | Port MoGe-2 vào vision, màn xác nhận số đo | B2–B4 | Đo phòng thật sai số < 2% |
| 4. Báo giá | Lập, gửi, version, duyệt, khoá, PDF | E1, E3, E5, E6 | Khách duyệt trên app |
| 5. Xem trước | Chọn vật liệu + retexture + so phương án | C2–C4 | Ảnh phòng mới đúng tỉ lệ |
| 6. Thi công | Tiến độ, phát sinh, đợt thanh toán | F1, F3, G1–G3 | Chạy hết 1 dự án mẫu |
| 7. Nghiệm thu | Punch list, biên bản, bảo hành, đánh giá | H1–H4 | |
| 8. AI phụ | AI kiểm tra báo giá, gợi ý vật liệu, chat | E2, C5, I1 | |

## Trạng thái (2026-12-12, AUTH_MODE=dev, STORAGE_MODE=file)
Đã chạy được trên máy thật, chưa nối Firebase:
- Giai đoạn 1: khách, dự án, lời mời ✅ (chưa demo 2 tài khoản bằng Firebase Auth)
- Giai đoạn 3: đo phòng MoGe-2 thật (phong2 < 2% khi biết 1 cạnh), xác nhận/sửa số đo, trừ cửa ✅
- Giai đoạn 2 (phần luồng): chọn công việc theo bề mặt → dự toán lưu theo dự án ✅; **định mức + bảng giá vẫn là số mẫu**
- Giai đoạn 4: báo giá version, gửi, duyệt, khoá snapshot ✅ (chưa PDF)
- Giai đoạn 6: tiến độ, đợt thanh toán 30/40/25 + giữ 5%, phát sinh ✅
- Giai đoạn 7: punch list, bàn giao → bảo hành, đóng dự án ✅ (chưa biên bản PDF, bảo hành H3, đánh giá H4)
Còn lại: Firebase (A1, A4, Storage), dữ liệu định mức/giá thật (D1, J1), PDF (E6, H2), retexture (C3), AI phụ (E2, C5, I1).


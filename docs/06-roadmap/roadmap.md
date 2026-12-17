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

## Trạng thái (2026-12-16, Postgres + Cloudinary + Firebase Auth)
Nguồn chi tiết: cột Trạng thái trong [bảng nghiệp vụ](../01-requirements/business-table.md) (cập nhật cùng commit).
- Giai đoạn 0–4 ✅: khách, dự án, lời mời (Firebase Auth: SĐT test chạy thật), đo phòng MoGe-2 (phong2 < 2%),
  dự toán theo định mức TT12/2021 + giá Sở XD Hà Nội quý III/2026, báo giá version / duyệt / khoá, PDF báo giá + hợp đồng.
- Giai đoạn 5 ✅: C3 xem trước vật liệu (retexture đúng tỉ lệ, so trước/sau), C4 so sánh phương án; D3 gạch sàn theo sơ đồ cắt.
- Giai đoạn 6 ✅: tiến độ + ảnh, phát sinh (giảm trừ vào đợt chưa trả), đợt thanh toán + ảnh chuyển khoản.
- Giai đoạn 7 ✅: punch list + ảnh, bàn giao, biên bản PDF, H3 bảo hành, H4 đánh giá thợ.
- J1 nạp công bố giá qua màn quản trị ✅.

- C5 trợ lý AI gợi ý vật liệu ✅ (services/assistant, ADR-0010; ảnh minh hoạ còn là ảnh giữ chỗ).

Còn lại: E7 (chat), AI phụ (E2, I1), P3 (A8, F2), sinh ảnh minh hoạ thật cho C5. B6 (tình trạng tường) đang thử nghiệm độc lập, chờ gắn vào dự án.
Dữ liệu: 58 mã định mức chưa đối chiếu văn bản gốc; giá nhân công / ca máy còn tạm (cần QĐ 2036, 2037/QĐ-SXD).

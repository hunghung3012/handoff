# Báo cáo: C2-norms-tt38-3-cities (668 việc TT38, giá 3 thành phố, tab Sở XD, Thị trường)

Nhánh: `feature/C2-norms-tt38-3-cities` · Kế hoạch: [C2-norms-tt38-3-cities](../plans/C2-norms-tt38-3-cities.md)

Codex làm các bước đầu, hết lượt giữa chừng nên Claude làm tiếp phần còn lại và kiểm toàn bộ. Phần Claude tự viết chưa có bên thứ hai xem lại.

## Đã làm

| Phần | Nội dung |
|---|---|
| [1] | Nạp 668 định mức Thông tư 38/2026, giá Đà Nẵng, Hà Nội, TP.HCM; tính tiền theo mã việc; ghi rõ nguồn từng đơn giá |
| [2] | Giá theo địa chỉ dự án, việc chung, khối lượng nhập tay, màn chọn việc, nhắc giá ước tính trước khi gửi, trợ lý AI dùng việc mới |
| [3] | Tab Sở XD chọn 3 thành phố, thêm 20 nhóm giữ nguyên đơn vị công bố |
| [5] | Mục Thị trường: 3 màn, tra giá mới mỗi lần bấm Tìm, lọc trong app, lưu vào Của tôi |

Quyết định: [ADR-0021](../../04-decisions/0021-tt38-city-prices-basis.md), [ADR-0022](../../04-decisions/0022-market-prices-serper-no-cache.md).

## Kiểm chứng

| Phần | Kết quả |
|---|---|
| 668 việc × 3 thành phố so với file Excel, gọi API thật | 2.004/2.004 tổng, lệch nhiều nhất 2 đ (cho phép 3 đ) |
| Chạy app bản release trên Chrome, 1 dự án mỗi thành phố | Đúng khu vực giá theo địa chỉ; dự toán, gửi báo giá, PDF chạy; khách không thấy ghi chú giá nội bộ |
| Báo giá có giá ước tính | Hiện hộp "Còn giá ước tính", phải bấm "Vẫn gửi" |
| Thị trường, 2 lần tra thật (4 lượt Serper) | Gõ chữ và đổi bộ lọc không gọi API; mỗi lần Tìm gọi đúng 1 lần; lưu 1 món vào Của tôi được |
| Màn rộng 400 và 1400 | Không tràn |

Test tự động lần cuối: gateway 253 đạt (3 bỏ qua), gateway trên Postgres 256, estimator trên Postgres 168, trợ lý 295, vision 31 (5 bỏ qua), ai-bridge 85, app 205; typecheck, ruff và `flutter analyze` sạch.

Ảnh: [việc và giá](C2-norms-tt38-3-cities/viec-va-gia.jpg) · [Thị trường](C2-norms-tt38-3-cities/thi-truong.jpg) · [Thị trường rộng 1400](C2-norms-tt38-3-cities/thi-truong-1400.jpg)

## Lỗi tìm thấy khi chạy thử và đã sửa
- Ô tick chưa chọn vẫn tô xanh đặc ở mọi màn (màu khai báo sai trong `app_theme.dart`).
- 3 dòng Sở XD Đà Nẵng đọc nhầm số trong tên thành giá (vd. "Cửa đi bằng nhôm kính 200 đ/m²"): bỏ hàng tính theo m², m³ có giá dưới 1.000 đ.
- "Sàn gỗ cốt đen" bị gợi ý vào nhóm Đèn; "2,143 m²/hộp (12 tấm)" bị hiểu là giá một bộ.

## Khác kế hoạch, hung đồng ý ngày 24/12/2026
- Gạch, sàn, đá có cỡ mà tên không ghi giá theo viên hay m² thì xếp vào nhóm chưa rõ, không chia ra đ/m². Vì vậy bấm nhóm Gạch, Sàn gỗ
  thường không có khung giá tham khảo.

## Còn lại
- 86 việc có đơn giá ước tính, cần người có nghề xem lại.
- Nút Nơi bán chưa lọc thật (đúng thiết kế). Nút "Tìm giá thị trường" ở màn chọn vật liệu chưa làm.
- Khoảng giá tham khảo gộp cả món cùng cỡ nhưng khác loại (vd. sơn 18 lít nội thất và ngoại thất).

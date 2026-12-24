# ADR-0025 — Lịch thi công thanh màu

Đã chốt ngày 24/12/2026 trong [kế hoạch F1](../ai-handoff/plans/F1-schedule-calendar.md).

## Bối cảnh

Thợ cần ước lượng ngày xong từ dự toán, điều chỉnh ngày khi thi công và cho khách xem
công việc theo ngày. Dự án cũ và dự án chưa có lịch vẫn cần ghi nhật ký và tính tiền như trước.

## Quyết định

Estimator cộng công bằng Decimal, xếp việc theo trình tự sửa nhà và tính ngày làm, ngày chờ.
Thợ có thể đổi thứ tự. Cấu hình gợi ý trong `terms.schedule` là tuỳ chọn. Khi đã ký, lịch thực tế
nằm riêng trong `schedules` và `schedule_tasks`. Thay đổi lịch không sửa snapshot hợp đồng.

Một dự án có tối đa một lịch. Mỗi dòng báo giá có một thanh theo chỉ số dòng, dùng % hiện có.
Việc tự thêm và phát sinh tăng đã duyệt có thể đánh dấu xong riêng. Gateway suy tình trạng theo
ngày Việt Nam để hiển thị màu. Nhật ký dùng chỉ số dòng hoặc ID việc, giữ ảnh nếu xoá việc.

Đổi nhiều thanh là một lần ghi. PostgreSQL khóa dòng lịch trong giao dịch. Phiên bản lịch
giúp phát hiện thay đổi chồng nhau. Các thao tác lịch không tự chuyển trạng thái dự án,
không đổi tiến độ chung và không mở đợt thanh toán.

## Hệ quả

Khách đã liên kết thấy lịch sau khi thợ lưu. Xem thử không tạo lịch. Trình tự mặc định
trong `data/schedule/trade-order.json` còn chờ người có chuyên môn xem lại. Thợ có thể
chọn thứ tự riêng cho công trình. Xem [nguồn OCE](../05-references/sources.md).

# ADR-0026 — Thợ xác nhận thay khách

Đã chốt ngày 24/12/2026 trong [kế hoạch F1](../ai-handoff/plans/F1-schedule-calendar.md), mục 4.

## Bối cảnh

Khách có thể đồng ý trực tiếp, qua điện thoại hoặc tin nhắn mà chưa dùng ứng dụng.
Thợ cần ghi nhận kết quả để tiếp tục công việc. Khách liên kết sau đó cần biết ai đã thao tác và khi nào.

## Quyết định

Chủ dự án dùng cùng API với khách để ghi nhận khách duyệt báo giá, duyệt phát sinh theo hạng mục,
trả tiền một đợt hoặc nhận bàn giao. Gateway yêu cầu `onBehalf.confirmedOn` theo ngày Việt Nam,
cho phép ghi chú và ảnh cùng dự án. Hệ thống tự ghi `confirmedBy` và `confirmedAt`.
Khách tự thao tác không gửi `onBehalf`. Việc xác nhận thay không chấp nhận lời mời hay mở quyền xem.
Từ chối, yêu cầu sửa, ghi lỗi, đánh giá và yêu cầu bảo hành vẫn thuộc khách.

Giữ các điều kiện trong [máy trạng thái](../01-requirements/state-machines.md).
Thợ xác nhận tiền đi qua cả hai bước báo trả và nhận tiền trong một giao dịch.
Riêng phát sinh đã có `transferRequestId`, thợ ghi tiền ở thẻ thanh toán phát sinh (G4)
để tránh ghi nhận hai lần. Khách vẫn có thể tự báo đã trả.
Ngày đồng ý chỉ dùng để hiển thị. Ngày ký, ngày bàn giao và thời hạn bảo hành dùng mốc hệ thống.
Gateway gửi riêng ngày đồng ý cho estimator để in nhãn tại đúng mục trên PDF.

Thợ có thể tự thu hồi báo giá đã gửi để sửa. Thao tác này ghi `revisedBy: contractor` trên bản cũ
và tạo nháp kế tiếp trong một giao dịch. Lệnh cập nhật kiểm tra trạng thái `sent` ngay khi ghi,
nên nếu khách duyệt cùng lúc chỉ một bên thành công. Bên còn lại nhận 409 và cần tải lại báo giá.

## Hệ quả

Migration `0035_on_behalf` thêm `on_behalf` cho báo giá, phát sinh và đợt thanh toán,
`handover_on_behalf` cho dự án, `revised_by` cho báo giá. Các cột mới cho phép NULL.
Giữ nguyên nội dung `snapshotOf` để xác minh cả báo giá đã khóa từ trước. Thông tin xác nhận thay
phản ánh việc thợ ghi nhận, không chứng minh khách đã đăng nhập hay trực tiếp bấm duyệt.

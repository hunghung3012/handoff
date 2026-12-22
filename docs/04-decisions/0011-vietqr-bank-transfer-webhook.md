# ADR-0011: Chuyển khoản VietQR, đối soát tự động qua webhook biến động số dư (SePay)

- Trạng thái: Đã chốt (2026-12-17). Bản đầu là thử nghiệm độc lập, chưa gắn đợt thanh toán (G1/G2).

## Bối cảnh
G2 hiện tại: khách bấm "đã trả" + ảnh chuyển khoản, thợ xác nhận tay. hung muốn: thợ gửi yêu cầu thanh toán, khách bấm
thanh toán ra mã QR đúng số tiền + nội dung, server tự xác nhận khi đúng tiền đúng mã. Không làm trung gian giữ tiền
(cần giấy phép trung gian thanh toán). Cổng VNPay/MoMo cần đăng ký doanh nghiệp và mất phí.

## Quyết định
- **QR**: tự dựng chuỗi VietQR theo chuẩn EMVCo của NAPAS (`vietqr.ts`, có CRC-16), QR động có số tiền + nội dung.
  Gateway dựng ảnh SVG từ chuỗi này để ứng dụng hiển thị.
- **Nội dung chuyển khoản = mã thanh toán duy nhất** `<PREFIX><6 ký tự>` (bỏ 0/O/1/I/L), vd. `HD7K2Q9X`.
  Tiền tố trùng cấu hình "Cấu trúc mã thanh toán" trên SePay (`PAYMENT_CODE_PREFIX`).
- **Tiền vào thẳng tài khoản thợ.** Dịch vụ đọc biến động số dư (SePay) POST webhook về `POST /v1/webhooks/sepay`.
  Gateway kiểm API Key (`Authorization: Apikey …`) hoặc HMAC-SHA256 (`X-SePay-Signature`, lệch giờ ≤ 5 phút),
  trả `200 {"success": true}` như SePay yêu cầu.
- **Chống trùng (idempotency, webhook là at-least-once)**: lớp 1 `UNIQUE (provider, provider_tx_id)` (id SePay); lớp 2 (22/12/2026,
  migration 0029) `UNIQUE (account_number, reference_code)` cho giao dịch SePay có mã tham chiếu ngân hàng, phòng SePay đồng bộ
  lại cùng giao dịch với id khác. Trùng lớp nào cũng bỏ qua, vẫn trả success, không cộng tiền lần 2.
- **Đối soát**: tổng các khoản đã khớp so với số yêu cầu do estimator tính (`/payments/reconcile`, luật 1) →
  `pending → partial → paid`. Chuyển thiếu: sinh lại QR đúng phần còn thiếu (cùng mã). Chuyển dư: vẫn `paid`,
  phần thừa vào sổ tiền thừa để thợ ghi "đã hoàn" hoặc "trừ lần sau" (chưa làm ví tích điểm: cần quy định riêng).
  Không khớp mã / yêu cầu đã huỷ → hàng chờ "chưa khớp", thợ gán tay. Tiền ra hoặc tài khoản lạ → `ignored`.
- **Đẩy trạng thái bằng SSE** (`GET /v1/bank-transfers/events`, kênh theo uid thợ + số tài khoản), không polling.
  Chọn SSE thay WebSocket vì chỉ cần server → app một chiều, chạy trên HTTP thường, qua được proxy/đường hầm.
  Bus sự kiện trong 1 tiến trình; chạy nhiều bản gateway thì đổi sang Postgres LISTEN/NOTIFY, giữ interface.
- **Biên nhận PDF** (estimator `/documents/receipt`) từ các giao dịch đã khớp, gồm giờ giao dịch, hình thức, thông tin
  ngân hàng nếu chuyển khoản, nội dung, số tiền, số tiền bằng chữ và mã SHA-256 của nội dung. Ghi rõ không thay hoá đơn GTGT.
- **Adapter**: `IncomingTx` trung lập; SePay là 1 adapter, bộ giả lập (dev) là adapter thứ 2 đi chung đường xử lý.
  Tài khoản nhận qua interface `BankAccountSource` (tạm đọc `.env`, sau đọc hồ sơ thợ).
- Trang test `GET /dev/bank-transfers` + `POST /v1/dev/bank-transfers/simulate` chỉ bật khi đăng nhập ảo được phép.

## Bổ sung 22/12/2026: gắn phát sinh nhập số tiền
- Phát sinh loại `manual` (thợ nhập số tiền, nội dung bắt buộc): **Xuất** → cộng HĐ + đợt thu + yêu cầu chuyển khoản gắn đợt,
  không qua khách duyệt (hung chốt). Yêu cầu gắn đợt không huỷ được (điều chỉnh bằng phát sinh giảm).
- Đối soát ra `paid` lần đầu → đợt `due | overdue → confirmed` trong cùng transaction với giao dịch làm đủ tiền.
- Khách (và ai xem được dự án) xem QR / lịch sử (chỉ giao dịch đã khớp, không có payload SePay) / biên nhận.
- SSE thêm kênh `project:<id>` (`GET /v1/projects/{id}/payment-events`); bus sự kiện dùng chung theo store.

## Bổ sung 22/12/2026 về tiền mặt, QR một phần và thông báo

Chỉ áp dụng cho phát sinh nhập số tiền đã **Xuất**. Cả hai hình thức cùng gắn với một yêu cầu để estimator
đối soát một lần trên toàn bộ giao dịch đã khớp, kể cả khi khách vừa chuyển khoản vừa trả tiền mặt.

- **Tiền mặt.** Chỉ thợ tạo yêu cầu được ghi khi còn thiếu. Thợ phải ghi chú (tối đa 500 ký tự) hoặc đính kèm
  từ 1 đến 5 ảnh dự án loại `payment`. Gateway lưu `proof` gồm người ghi, ghi chú và danh sách ID ảnh.
  Sau khi khoá yêu cầu, gateway lấy toàn bộ số còn thiếu nếu `full = true` (mặc định) hoặc kiểm tra số nhập
  trong khoảng 1 đồng đến số còn thiếu. Giao dịch `cash` khớp ngay, không cần webhook hay khách xác nhận.
- **VietQR.** Thợ và khách mặc định thấy QR cho toàn bộ số còn thiếu. Khi chọn một phần, Flutter gọi
  `GET /v1/bank-transfers/{id}/qr.svg?amount=N`. Gateway dựng SVG cùng mã thanh toán, không lưu lựa chọn này
  để hai bên có thể chọn độc lập. Chỉ số tiền thực nhận mới tham gia đối soát.
- **Lịch sử và biên nhận.** Dòng chuyển khoản nền xanh lá, dòng tiền mặt nền xanh dương kèm ghi chú và ảnh nếu có.
  Khi đủ tiền, PDF có cột “Hình thức”. Dòng tiền mặt ghi “–” ở cột “Mã giao dịch”.
- **Chat E7.** Sau khi giao dịch khớp được lưu (webhook, gán tay hoặc tiền mặt), gateway gửi một tin hệ thống
  vào cuộc chat thợ ↔ khách với `clientMsgId = pay-<txId>` để tránh trùng. Nếu gửi lỗi, gateway ghi log và giữ
  kết quả thanh toán. Thẻ xanh lá mở chi tiết tại thời điểm nhận tiền và cho tải biên nhận khi đã đủ.
  Cả hai bên nhận `message.new` qua WebSocket. App đang mở hiện toast khoảng 5 giây kể cả trong cuộc chat đó.
  Bấm toast hoặc “Xem phát sinh” để mở tab Phát sinh của dự án. SSE vẫn cập nhật thẻ thanh toán.

## Hệ quả
- Mỗi thợ phải tự liên kết tài khoản ngân hàng với SePay (bản hiện tại: 1 tài khoản chung trong `.env`).
- Gateway phải gọi được từ internet để SePay gửi webhook (dev: đường hầm cloudflared/ngrok).
- Khách gõ sai nội dung (hoặc ngân hàng cắt nội dung) → không tự khớp, phải gán tay; số tiền khoá trong QR nên ít sai.
- Đợt thanh toán thường (G1/G2) vẫn theo quy trình cũ. Chưa hỗ trợ sửa hoặc xoá giao dịch tiền mặt đã ghi.

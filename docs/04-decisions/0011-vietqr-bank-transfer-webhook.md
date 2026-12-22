# ADR-0011: Chuyển khoản VietQR, đối soát tự động qua webhook biến động số dư (SePay)

- Trạng thái: Đã chốt (2026-12-17). Bản đầu là thử nghiệm độc lập, chưa gắn đợt thanh toán (G1/G2).

## Bối cảnh
G2 hiện tại: khách bấm "đã trả" + ảnh chuyển khoản, thợ xác nhận tay. hung muốn: thợ gửi yêu cầu thanh toán, khách bấm
thanh toán ra mã QR đúng số tiền + nội dung, server tự xác nhận khi đúng tiền đúng mã. Không làm trung gian giữ tiền
(cần giấy phép trung gian thanh toán). Cổng VNPay/MoMo cần đăng ký doanh nghiệp và mất phí.

## Quyết định
- **QR**: tự dựng chuỗi VietQR theo chuẩn EMVCo của NAPAS (`vietqr.ts`, có CRC-16), QR động có số tiền + nội dung.
  Không gọi dịch vụ ngoài để sinh QR; app tự vẽ QR từ chuỗi.
- **Nội dung chuyển khoản = mã thanh toán duy nhất** `<PREFIX><6 ký tự>` (bỏ 0/O/1/I/L), vd. `HD7K2Q9X`.
  Tiền tố trùng cấu hình "Cấu trúc mã thanh toán" trên SePay (`PAYMENT_CODE_PREFIX`).
- **Tiền vào thẳng tài khoản thợ.** Dịch vụ đọc biến động số dư (SePay) POST webhook về `POST /v1/webhooks/sepay`.
  Gateway kiểm API Key (`Authorization: Apikey …`) hoặc HMAC-SHA256 (`X-SePay-Signature`, lệch giờ ≤ 5 phút),
  trả `200 {"success": true}` như SePay yêu cầu.
- **Chống trùng**: `UNIQUE (provider, provider_tx_id)`; webhook gửi lại → bỏ qua, vẫn trả success.
- **Đối soát**: tổng các khoản đã khớp so với số yêu cầu do estimator tính (`/payments/reconcile`, luật 1) →
  `pending → partial → paid`. Chuyển thiếu: sinh lại QR đúng phần còn thiếu (cùng mã). Chuyển dư: vẫn `paid`,
  phần thừa vào sổ tiền thừa để thợ ghi "đã hoàn" hoặc "trừ lần sau" (chưa làm ví tích điểm: cần quy định riêng).
  Không khớp mã / yêu cầu đã huỷ → hàng chờ "chưa khớp", thợ gán tay. Tiền ra hoặc tài khoản lạ → `ignored`.
- **Đẩy trạng thái bằng SSE** (`GET /v1/bank-transfers/events`, kênh theo uid thợ + số tài khoản), không polling.
  Chọn SSE thay WebSocket vì chỉ cần server → app một chiều, chạy trên HTTP thường, qua được proxy/đường hầm.
  Bus sự kiện trong 1 tiến trình; chạy nhiều bản gateway thì đổi sang Postgres LISTEN/NOTIFY, giữ interface.
- **Biên nhận PDF** (estimator `/documents/receipt`) từ dữ liệu ngân hàng: giờ giao dịch, ngân hàng, mã tham chiếu
  (`referenceCode`) + id SePay, nội dung, số tiền, số tiền bằng chữ, mã SHA-256 của nội dung. Ghi rõ không thay hoá đơn GTGT.
- **Adapter**: `IncomingTx` trung lập; SePay là 1 adapter, bộ giả lập (dev) là adapter thứ 2 đi chung đường xử lý.
  Tài khoản nhận qua interface `BankAccountSource` (tạm đọc `.env`, sau đọc hồ sơ thợ).
- Trang test `GET /dev/bank-transfers` + `POST /v1/dev/bank-transfers/simulate` chỉ bật khi đăng nhập ảo được phép.

## Bổ sung 22/12/2026: gắn phát sinh nhập số tiền
- Phát sinh loại `manual` (thợ nhập số tiền, nội dung bắt buộc): **Xuất** → cộng HĐ + đợt thu + yêu cầu chuyển khoản gắn đợt,
  không qua khách duyệt (hung chốt). Yêu cầu gắn đợt không huỷ được (điều chỉnh bằng phát sinh giảm).
- Đối soát ra `paid` lần đầu → đợt `due | overdue → confirmed` trong cùng transaction với webhook.
- Khách (và ai xem được dự án) xem QR / lịch sử (chỉ giao dịch đã khớp, không có payload SePay) / biên nhận.
- SSE thêm kênh `project:<id>` (`GET /v1/projects/{id}/payment-events`); bus sự kiện dùng chung theo store.

## Hệ quả
- Mỗi thợ phải tự liên kết tài khoản ngân hàng với SePay (bản hiện tại: 1 tài khoản chung trong `.env`).
- Gateway phải gọi được từ internet để SePay gửi webhook (dev: đường hầm cloudflared/ngrok).
- Khách gõ sai nội dung (hoặc ngân hàng cắt nội dung) → không tự khớp, phải gán tay; số tiền khoá trong QR nên ít sai.
- Còn lại: gắn yêu cầu với đợt thanh toán / phần việc tiến độ, màn Flutter, tiền mặt có bằng chứng (thiết kế riêng).

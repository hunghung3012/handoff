# Chuyển khoản thật qua SePay + ngrok (G4, ADR-0011)

Gateway chạy trên máy dev (`localhost:8080`), còn SePay ở internet nên phải đi qua một **đường hầm** (ngrok,
tên miền cố định miễn phí) mới gửi được webhook "có tiền vào". Không cần tiền thật thì bỏ qua file này:
trang `http://localhost:8080/dev/bank-transfers` có nút giả lập đi đúng đường xử lý webhook.

## Mỗi lần bật máy

Không phải cấu hình lại gì: tài khoản nhận, secret webhook nằm trong `services/gateway/.env`, authtoken ngrok
trong cấu hình ngrok, tên miền ngrok cố định nên URL trên SePay không đổi. Chỉ cần chạy:

```powershell
./scripts/dev.ps1 -Tunnel        # backend + Flutter + cửa sổ ngrok (thêm -NoApp nếu chỉ cần backend)
```

hoặc mở đường hầm riêng: `./scripts/tunnel.ps1`. Kiểm tra từ ngoài:
`https://<NGROK_DOMAIN>/health` phải ra `{"status":"ok",...}`. Để nguyên cửa sổ ngrok khi đang test.

Thử: mở `http://localhost:8080/dev/bank-transfers` → tạo yêu cầu 2.000đ → **dùng tài khoản ngân hàng khác** quét QR
(tự chuyển cho chính mình thường không có biến động "tiền vào") → vài giây sau trang tự sang "Đã thanh toán"
(đẩy qua SSE), tải được biên nhận PDF. Mục "Dữ liệu gốc SePay gửi về" hiện nguyên JSON.

## Cài lần đầu (máy mới)

1. **Tài khoản nhận + mã** trong `services/gateway/.env` (mẫu ở `.env.example`):
   `VIETQR_BANK_BIN` (BIN NAPAS 6 số, MB = 970422), `VIETQR_ACCOUNT_NO`, `VIETQR_ACCOUNT_NAME` (IN HOA không dấu),
   `VIETQR_BANK_NAME`, `PAYMENT_CODE_PREFIX=HD`. Tài khoản cá nhân dùng được, không cần doanh nghiệp.
2. **ngrok**: `winget install --id Ngrok.Ngrok`, đăng ký dashboard.ngrok.com → *Your Authtoken* →
   `ngrok config add-authtoken <token>`. *Domains* có sẵn 1 tên miền miễn phí `....ngrok-free.dev`:
   ghi vào `.secrets/local.env` dòng `NGROK_DOMAIN=<tên miền>` (không có `https://`).
3. **Webhook SePay** (my.sepay.vn → Tích hợp WebHooks → Thêm): sự kiện *Có tiền vào*, tài khoản nhận ở bước 1,
   URL `https://<NGROK_DOMAIN>/v1/webhooks/sepay`, xác thực **HMAC-SHA256**, kiểu dữ liệu JSON.
   Secret SePay chỉ hiện 1 lần → `.env`: `SEPAY_WEBHOOK_AUTH=hmac`, `SEPAY_WEBHOOK_SECRET=whsec_...`.
   (Chọn API Key thì `SEPAY_WEBHOOK_AUTH=apikey` + `SEPAY_WEBHOOK_API_KEY`.)
4. Sửa `.env` xong phải khởi động lại gateway. Trang test hiện "Webhook SePay: HMAC ✓" là đúng.

## Dữ liệu SePay gửi về

Một lần chuyển thật (17/12/2026), nguyên payload:

```json
{
  "id": 108311766, "gateway": "MBBank", "transactionDate": "2026-12-17 18:27:00",
  "accountNumber": "99922xxxxxx", "subAccount": null, "code": null,
  "content": "HD4PG6UB M2QB4CQL/746973", "description": "BankAPINotify HD4PG6UB M2QB4CQL/746973",
  "transferType": "in", "transferAmount": 2000, "accumulated": 0, "referenceCode": "FT26351504067005"
}
```

- `id`: mã giao dịch của SePay, khoá chống trùng (`UNIQUE (provider, provider_tx_id)`).
- `referenceCode`: mã giao dịch ngân hàng (in trên biên nhận). `transactionDate`: giờ VN.
- `code`: SePay tự tách mã nếu đã cấu hình "Cấu trúc mã thanh toán"; `null` thì gateway tự tìm `HD…` trong `content`.
- Ngân hàng có thể chèn thêm chữ vào `content` (như `M2QB4CQL/746973`), nên gateway tìm mã theo mẫu, không so cả chuỗi.
- SePay **không** gửi tên / số tài khoản người chuyển (chỉ có trong `description` tuỳ ngân hàng).

## Sự cố

- **Windows Defender xoá ngrok.exe** (báo `Trojan:Win32/Kepavll!rfn`): nhận diện theo hành vi, hay bắt nhầm
  ngrok. Gặp ngày 17/12/2026; chủ máy vào Windows Security → Protection history → Allow on device, rồi cài lại.
- **ERR_NGROK_3200 (endpoint offline)**: cửa sổ ngrok đã tắt → chạy lại `./scripts/tunnel.ps1`.
- **ERR_NGROK_8012**: gateway chưa chạy (hoặc ngrok trỏ `localhost` ra IPv6) → bật `dev.ps1`, dùng `127.0.0.1:8080`.
- **SePay báo "Tên miền phải phân giải được DNS"**: đường hầm chưa chạy. Đường hầm nhanh của cloudflared
  (`trycloudflare.com`) từng không tạo được bản ghi DNS (lỗi 1016) nên repo dùng ngrok.
- **Webhook 401**: secret trong `.env` khác secret trên SePay (tạo lại webhook là secret đổi), hoặc giờ máy lệch > 5 phút.

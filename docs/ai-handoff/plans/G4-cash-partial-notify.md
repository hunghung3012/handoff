# Kế hoạch: phát sinh nhập số tiền: tiền mặt có bằng chứng, QR một phần, tin chat + toast khi nhận tiền

- Mã nghiệp vụ: G4 (+ E7) · Nhánh: `feature/G4-cash-partial-notify` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md). Nối tiếp [`G4-change-order-qr.md`](G4-change-order-qr.md) (đã trên main).
- **Chỉ áp dụng cho phát sinh nhập số tiền** (yêu cầu chuyển khoản có `projectId`). Đợt thanh toán thường: chưa làm (hung chốt 22/12).

## 1. Mục tiêu (người dùng thấy gì)
1. **Tiền mặt có bằng chứng** (thợ): trên thẻ phát sinh chưa trả đủ có nút **"Đã nhận tiền mặt"** → hộp: ô tick **"Toàn bộ (X đ)"**
   (mặc định tick = số còn thiếu); bỏ tick thì nhập số tiền (1 … số còn thiếu). **Ghi chú hoặc ảnh: bắt buộc ít nhất 1.**
   Không cần khách xác nhận. Tiền mặt cộng chung vào "đã nhận" (đủ → thẻ xanh, đợt tự "Đã nhận" như chuyển khoản).
2. **QR một phần** (thợ và khách): khối QR có ô tick **"Chuyển toàn bộ"** (mặc định tick = QR số còn thiếu); bỏ tick → nhập số
   tiền → QR đổi sang đúng số đó (cùng mã `HD…`). Khách chuyển bao nhiêu thì đối soát bấy nhiêu (đã có).
3. **Lịch sử**: dòng **chuyển khoản nền xanh lá** "Chuyển khoản", dòng **tiền mặt nền xanh dương** "Tiền mặt" + ghi chú + ảnh nhỏ.
   **Biên nhận PDF** có cột **"Hình thức"** (Chuyển khoản / Tiền mặt).
4. **Tin chat với khách**: mỗi lần nhận tiền (chuyển khoản khớp mã hoặc thợ ghi tiền mặt) có **1 tin hệ thống** trong cuộc chat
   thợ ↔ khách của dự án: **khung xanh lá**, dòng chính "Đã nhận 1.500.000 đ · Phát sinh #2 · <tên dự án>". **Bấm vào xổ xuống
   ngay trong khung chat** chi tiết hơn: hình thức, thời gian, ngân hàng + mã giao dịch (hoặc ghi chú tiền mặt), đã nhận / tổng,
   còn thiếu hoặc "Đã thanh toán đủ", nút "Xem phát sinh" và "Tải biên nhận" (khi đã đủ). Thoát màn chat rồi vào lại → đóng lại.
5. **Toast**: ai đang mở app (thợ, khách, ở bất kỳ màn nào) khi có tin hệ thống thanh toán mới thì hiện toast
   "Đã nhận 1.500.000 đ cho Phát sinh #2 (<dự án>)"; bấm toast mở dự án ở tab Phát sinh. (Thông báo đẩy khi app đóng: ngoài phạm vi.)

## 2. Phạm vi
Được sửa: `services/gateway/src/modules/{bank-transfers,chats,change-orders}/`, `services/gateway/src/realtime/` (chỉ nếu cần kiểu sự
kiện), `services/gateway/src/store/` (types, migration mới, memory/pg), `services/gateway/test/`,
`services/estimator/src/estimator/documents.py` + `tests/test_documents.py` (cột Hình thức),
`apps/mobile/lib/src/features/{change_orders,direct_chat}/`, `apps/mobile/lib/src/app.dart` hoặc chỗ đặt lớp toast toàn app (chỉ thêm
lắng nghe), `apps/mobile/test/`, docs ở mục [9], `README.md` (mục Codex, xem [9]).
Không được sửa: assistant, vision, đợt thanh toán thường (G1/G2), trang `/dev/bank-transfers`. Không thêm thư viện.

## 3. Hiện trạng code
| File | Đang làm gì |
|---|---|
| `gateway/src/modules/bank-transfers/bank-transfers.service.ts` | `ingest` (webhook) / `assign` → `reconcile` (estimator) trong transaction; đủ lần đầu → đợt `confirmed`; `readable()` cho người xem dự án; publish `user:`, `account:`, `project:` sau commit; `qrSvg` dùng `qrPayload` đã lưu. |
| `gateway/src/store/types.ts` `BankTransaction` | provider `sepay \| simulator`, `match`, `raw`… UNIQUE (provider, provider_tx_id). |
| `gateway/src/modules/change-orders/change-orders.service.ts` | `list` trả `payment` (giao dịch matched: transactionAt, gateway, referenceCode, providerTxId, content, amountVnd). |
| `gateway/src/modules/chats/*` | E7: cuộc theo dòng khách (`chatConversations.getByClientId`), tin `ChatMessage` (senderRole contractor \| client), `chatHub` phát `message.new` cho 2 bên, WebSocket `chats.ws.ts`. |
| `services/estimator/src/estimator/documents.py` `ReceiptTx` (gateway gọi `/documents/receipt` qua `src/clients/python.ts`) | Biên nhận: bảng giao dịch (thời gian, ngân hàng, mã, nội dung, số tiền). |
| `apps/mobile/.../change_orders/change_order_payment_card.dart` | Thẻ thanh toán: QR (`ChangeOrderQr`), ngân hàng, lịch sử `_TransactionRow` (nền xanh lá), biên nhận. |
| `apps/mobile/.../direct_chat/*` | `ChatSocket` (WebSocket toàn app, singleton), `ChatUnreadCubit` (singleton, nghe socket), màn chat. |

## 4. Các bước (mỗi bước 1 commit)

### [1] Store: tiền mặt + tin hệ thống
Migration mới (số tiếp theo trên main):
- `bank_transactions`: CHECK provider thêm `'cash'`; thêm cột `proof jsonb` (`{ photoIds: string[], note?: string, recordedBy: string }`).
- `chat_messages`: CHECK sender_role thêm `'system'`; thêm cột `system jsonb` (payload tin hệ thống).
Types: `BankTxProvider` thêm `'cash'`, `BankTransaction.proof?`; `ChatMessage.senderRole` thêm `'system'`, `ChatMessage.system?: SystemPayload`
với `SystemPayload = { type: 'payment', projectId, projectName, changeOrderId?, label (vd. "Phát sinh #2"), title?, method: 'transfer' | 'cash',
amountVnd, receivedVnd, totalVnd, remainingVnd, status, requestId, code, transactionAt, gateway?, referenceCode?, note? }`.

### [2] Gateway: ghi tiền mặt
- `POST /v1/bank-transfers/:id/cash` (thợ = người tạo yêu cầu, yêu cầu có `projectId`, trạng thái `pending | partial`):
  body `{ full: boolean = true, amountVnd?: int > 0, note?: trim ≤ 500, photoIds: string[] ≤ 5 }`. `full` → số tiền = `remainingVnd`;
  không full → `amountVnd` bắt buộc, ≤ `remainingVnd` (vượt → 400). Thiếu cả note lẫn ảnh → 400 "Cần ghi chú hoặc ảnh".
  Ảnh: ảnh dự án kind `payment` (dùng `photosService.attach` như G2).
- Trong 1 transaction: khoá yêu cầu (như `ingest`), tạo `BankTransaction` provider `cash`, `providerTxId` = uuid, `gateway` "Tiền mặt",
  `accountNumber` = tài khoản của yêu cầu, `direction 'in'`, `match 'matched'`, `requestId`, `content` = note ?? "Tiền mặt",
  `transactionAt` = now, `proof`, `raw` = `{ cash: true }` → `reconcile` (đủ → đợt `confirmed`, đã có). Sau commit publish như `assign`.
- `payment.transactions` trong list phát sinh thêm `method` ('transfer' | 'cash'), `note?`, `photos?` (views ảnh) cho dòng tiền mặt.
- Receipt: gửi thêm `method` mỗi giao dịch.

### [3] Gateway: QR một phần
`GET /v1/bank-transfers/:id/qr.svg?amount=N`: N nguyên, 1 … `remainingVnd` (yêu cầu chưa `paid`/`cancelled`) → QR VietQR số N, cùng mã
(dựng bằng `buildVietQr`, không lưu). Không có `amount` → như cũ. Sai → 400. Quyền như `qrSvg` hiện tại.

### [4] Gateway: tin hệ thống trong chat
- `chatsService.postSystem(projectId, payload)`: project → `clientId` → client → `getOrCreate` cuộc → tạo `ChatMessage`
  (`senderRole 'system'`, `senderUid 'system'`, `clientMsgId = 'pay-' + txId` → gửi lại không trùng nhờ UNIQUE, bắt lỗi trùng thì bỏ qua),
  `text` = dòng chính, `system` = payload; cập nhật `lastMessageSeq` như tin thường; `chatHub` phát `message.new` cho **cả thợ và khách**.
  `messageDto` trả `system` cho tin hệ thống. Tin hệ thống không trả lời được (`replyToId` tới nó → 400 như tin không tồn tại là đủ).
- Gọi sau commit ở `ingest` (tin khớp mã, yêu cầu có `projectId`, `duplicate = false`), `assign`, và ghi tiền mặt [2]. Lấy tên dự án, nhãn
  "Phát sinh #n" + `title` từ phát sinh có `transferRequestId` = yêu cầu. Lỗi gửi chat **không** làm hỏng webhook (log rồi bỏ qua: tiền đã
  ghi đúng; ghi rõ trong comment vì sao).

### [5] Gateway: test
`test/change-order-cash-notify.test.ts`: tiền mặt toàn bộ / một phần / vượt còn thiếu (400) / thiếu cả note và ảnh (400) / khách gọi (403|404)
/ sau khi đủ thì 409; tiền mặt + chuyển khoản cộng chung, đủ → đợt confirmed; list có `method`; `qr.svg?amount` (đúng số trong payload
`parseTlv` trường 54, vượt → 400); tin hệ thống: chuyển khoản khớp → 1 tin trong cuộc của khách đúng payload, webhook gửi lại không tạo tin
thứ 2, tiền mặt cũng tạo tin; khách và thợ đều nhận `message.new` (dùng chatHub giả hoặc như test chat hiện có). Test cũ xanh, `pnpm test:pg`.

### [6] Estimator: cột Hình thức trên biên nhận
`ReceiptTx.method: Literal['transfer','cash'] = 'transfer'`; bảng giao dịch thêm cột "Hình thức" (Chuyển khoản / Tiền mặt); dòng tiền mặt cột
"Mã giao dịch" ghi "–". Test `test_documents.py` có 1 dòng tiền mặt.

### [7] Flutter: thẻ thanh toán (tiền mặt, QR một phần, lịch sử 2 màu)
- Repository: `recordCash(requestId, {full, amountVnd, note, photoIds})`, `qrSvg(requestId, {int? amount})`.
- Nút **"Đã nhận tiền mặt"** (chỉ thợ, thẻ chưa đủ) → hộp: tick "Toàn bộ (X đ)" mặc định; bỏ tick hiện ô số tiền (định dạng như form
  nhập số tiền, kiểm 1 … còn thiếu); ghi chú nhiều dòng; đính ảnh (widget đính ảnh hiện có, kind `payment`); kiểm "cần ghi chú hoặc ảnh".
- Khối QR: tick **"Chuyển toàn bộ (X đ)"** mặc định; bỏ tick → ô số tiền → QR tải lại theo `amount` (đợi gõ xong ~400ms).
- `_TransactionRow`: `method == 'cash'` → nền xanh dương nhạt, nhãn "Tiền mặt", ghi chú, ảnh nhỏ (bấm xem); chuyển khoản → nền xanh lá như
  cũ, nhãn "Chuyển khoản".

### [8] Flutter: tin chat hệ thống + toast toàn app
- Domain chat: tin có `senderRole 'system'` + `system` → không vẽ bong bóng thường mà vẽ **thẻ thanh toán khung xanh lá** (rộng gần hết
  khung chat, giữa màn): biểu tượng tiền, dòng chính đậm "Đã nhận X · Phát sinh #n", dòng phụ tên dự án + giờ. **Bấm → xổ xuống**
  (AnimatedSize) phần chi tiết như mục 1.4; bấm lần nữa thu lại. Trạng thái mở chỉ nằm trong State của màn chat → thoát ra vào lại là đóng.
  Nút "Xem phát sinh" → `context.go('/projects/<id>?tab=changeOrders')`; "Tải biên nhận" → tải PDF như thẻ phát sinh.
- Không cho trả lời / chọn tin hệ thống (nếu chat có thao tác trả lời).
- **Toast toàn app**: chỗ đang nghe socket toàn app (`ChatUnreadCubit` hoặc 1 listener mới đăng ký cùng chỗ) gặp `message.new` có
  `system.type == 'payment'` → toast "Đã nhận X cho Phát sinh #n (<dự án>)" (dùng cơ chế toast / TaskFeedback sẵn có, giữ ~5 giây), bấm →
  mở dự án tab Phát sinh. Đang ở chính màn chat của cuộc đó thì vẫn hiện toast (để chắc người dùng thấy).
- Unread: tin hệ thống tính như tin mới (đã là hành vi mặc định).

### [9] Docs + README
- `state-machines.md` (giao dịch tiền mặt: thợ ghi, matched ngay), `business-table.md` (G4: tiền mặt, QR một phần, tin chat + toast),
  ADR-0011 bổ sung, ADR-0015 (E7) 1 dòng "tin hệ thống thanh toán", OpenAPI (`/cash`, `qr.svg?amount`, `system` trong tin chat).
- `README.md` gốc, mục làm việc với Codex: thêm quy ước **"Trước mỗi lần giao việc / nhắn Codex, Claude báo 1 dòng trong thread:
  `🤖 Giao Codex: <việc>` để hung biết"** (hung chốt 22/12/2026). Đồng thời ghi vào `docs/ai-handoff/README.md` mục "Claude giao việc cho Codex".

## 5. Test bắt buộc
[5], [6], Flutter `test/change_orders_ui_test.dart` (tiền mặt toàn bộ / một phần, kiểm thiếu note+ảnh, QR một phần gọi đúng `amount`,
dòng tiền mặt nền xanh dương) và test chat (thẻ hệ thống xổ / thu, toast khi có `message.new` hệ thống). Cuối: `scripts/test-all.ps1`
(hoặc từng phần nếu thư mục thiếu `.env`) + `pnpm test:pg`.

## 6. Docs
Mục [9].

## 7. Tiêu chí xong
- [ ] Thợ ghi tiền mặt toàn bộ (mặc định) hoặc một phần, bắt buộc ghi chú hoặc ảnh; cộng chung, đủ → xanh + đợt "Đã nhận".
- [ ] QR mặc định toàn bộ; bỏ tick nhập số → QR đúng số đó.
- [ ] Lịch sử 2 màu (chuyển khoản xanh lá, tiền mặt xanh dương); biên nhận có cột Hình thức.
- [ ] Mỗi lần nhận tiền có 1 tin hệ thống khung xanh lá trong chat thợ ↔ khách, bấm xổ chi tiết, ra vào lại thì đóng; không trùng khi webhook gửi lại.
- [ ] Toast toàn app cho cả thợ và khách, bấm mở tab Phát sinh.
- [ ] README có quy ước báo "🤖 Giao Codex". Test cũ xanh.

## 8. Ngoài phạm vi
QR / tiền mặt cho đợt thanh toán thường; thông báo đẩy khi app đóng (E7c); biểu đồ dòng tiền; sửa / xoá dòng tiền mặt đã ghi
(ghi nhầm thì xử lý ở bản sau).

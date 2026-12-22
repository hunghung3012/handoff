# Kế hoạch: chi phí phát sinh nhập số tiền → Xuất → QR chuyển khoản tự xác nhận

- Mã nghiệp vụ: G4 (+ F3) · Nhánh: `feature/G4-change-order-qr` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md). Quyết định của hung (22/12/2026): xem mục 1.

## 1. Mục tiêu (người dùng thấy gì)
Tab **Phát sinh** của dự án (web/app thật, dự án đã ký HĐ):
- Thợ bấm "Phát sinh mới" → chọn **"Nhập số tiền"** (mới) hoặc "Theo hạng mục" (cách cũ, giữ nguyên).
- Form "Nhập số tiền": **Tiêu đề** (không bắt buộc), **Nội dung** (bắt buộc), **Ảnh** (không bắt buộc, như form cũ),
  **Số tiền** (đồng, số nguyên > 0, là tổng khách trả, đã gồm VAT nếu có; chỉ khoản thu thêm). Lưu = nháp.
- Thợ bấm **Xuất** → **không cần khách duyệt** (hung chốt) → khoản được cộng vào giá trị HĐ, sinh đợt thu
  "Phát sinh #n", sinh **yêu cầu chuyển khoản VietQR** gắn đợt đó → hiện **QR** (đúng số tiền + mã `HD…`).
- Thẻ phát sinh (cả thợ và khách đều thấy, khách không thấy nháp): tiêu đề, nội dung, ảnh, số tiền, trạng thái thanh toán,
  QR + ngân hàng / STK / tên / nội dung chuyển (nút chép), **lịch sử chuyển khoản** (giờ ngân hàng, ngân hàng, mã giao dịch,
  nội dung, số tiền). Đủ tiền → thẻ **xanh** "Đã thanh toán" + nút **tải biên nhận PDF**; thiếu → **cam** "còn thiếu X"
  + QR bù phần thiếu; thừa → ghi "thừa X". Tiền vào thì thẻ tự cập nhật (SSE), không phải tải lại.
- SePay báo tiền vào khớp mã → đợt "Phát sinh #n" **tự thành "Đã nhận"** (không cần thợ bấm xác nhận).
- Tài khoản nhận: tài khoản trong `services/gateway/.env` (`VIETQR_*`) cho mọi thợ (tạm, hung chốt).

## 2. Phạm vi
Được sửa: `services/gateway/src/modules/{change-orders,bank-transfers,payments}/`, `services/gateway/src/store/`
(types, migration mới, memory/pg nếu cần), `services/gateway/test/`, `apps/mobile/lib/src/features/change_orders/`,
`apps/mobile/test/` (test change orders), `packages/api-contracts/openapi.yaml`, `docs/01-requirements/{business-table,state-machines}.md`,
`docs/04-decisions/0011-vietqr-bank-transfer-webhook.md` (mục bổ sung).
Không được sửa: estimator, assistant, vision, các feature Flutter khác, trang `/dev/bank-transfers` (giữ nguyên để test).
Không thêm thư viện (Flutter đã có `flutter_svg`, gateway đã có `qrcode`).

## 3. Hiện trạng code
| File | Đang làm gì |
|---|---|
| `gateway/src/modules/change-orders/change-orders.service.ts` | F3: `ChangeOrderBody` (reason, lines ≥ 1, photoIds) → `price()` gọi estimator `/quote/delta`; `create/update/list/send/cancel/respond`. `respond('approved')` trong transaction: cập nhật `project.contract` qua `python.contractValue`, phát sinh tăng → tạo milestone `Phát sinh #n` (`trigger signing`, `changeOrderId`) rồi `paymentsService.evaluate` (thành `due`). |
| `gateway/src/modules/change-orders/change-orders.routes.ts` | `POST /v1/projects/:id/change-orders`, `GET` list, `PUT /v1/change-orders/:id`, `send`, `cancel`, `approve`, `reject`. |
| `gateway/src/store/types.ts` `ChangeOrder` | reason, lines, photoIds, delta (Money3), deltaVnd, warnings, deduction… |
| `gateway/src/modules/payments/payments.service.ts` | `MILESTONE_TRANSITIONS` (`due → client_paid → confirmed`), `evaluate`. |
| `gateway/src/modules/bank-transfers/bank-transfers.service.ts` | G4: `TransferRequest` (đã có trường `projectId?`, `milestoneId?` chưa dùng), `create` (theo thợ, tài khoản `.env`), `reconcile` (estimator `/payments/reconcile`; thiếu → QR bù; đủ/dư → `paid`), `ingest` (webhook), `get/qrSvg/receipt` chỉ cho người tạo (`owned`), SSE bus kênh `user:<uid>`, `account:<stk>`. |
| `gateway/src/modules/bank-transfers/bank-transfers.routes.ts` | `/v1/bank-transfers/*`, `/v1/webhooks/sepay`, `/v1/bank-transfers/events` (SSE, fetch đọc luồng). |
| `apps/mobile/lib/src/features/change_orders/change_orders_tab.dart` | Thẻ phát sinh + nút theo vai; `change_order_page.dart` form theo hạng mục; `change_orders_repository.dart`. |

## 4. Các bước (mỗi bước 1 commit)

### [1] Store: phát sinh nhập số tiền
- `ChangeOrder` thêm `kind: 'items' | 'manual'` (mặc định 'items', dữ liệu cũ = items), `title?: string`,
  `exportedAt?: string`, `transferRequestId?: string`.
- Migration mới (số tiếp theo sau migration cuối trên main) `ALTER TABLE change_orders ADD COLUMN kind text NOT NULL DEFAULT 'items'
  CHECK (kind IN ('items','manual')), ADD COLUMN title text CHECK (length(title) <= 200), ADD COLUMN exported_at timestamptz,
  ADD COLUMN transfer_request_id uuid`. Memory store không cần đổi (bảng chung).

### [2] Gateway: tạo / sửa / Xuất phát sinh nhập số tiền
- Schema mới `ManualChangeOrderBody`: `{ kind: 'manual', title?: trim ≤ 200, reason: trim 1..2000 ('Phát sinh phải có nội dung'),
  photoIds (như cũ), amountVnd: int > 0 ≤ 10_000_000_000 }`. Route POST/PUT nhận `kind` để chọn schema
  (`kind` vắng = 'items', schema cũ, không đổi hành vi).
- Manual: `lines: []`, `delta: {min, median, max} = amountVnd`, `deltaVnd = amountVnd`, `warnings: []`. **Không gọi estimator**
  (số tiền là số thợ nhập, không phải phép tính; luật 1 không vi phạm).
- Tách phần sau khi duyệt trong `respond` thành hàm dùng chung `applyApproved(s, p, co)` (cập nhật HĐ + milestone /
  deduction), hành vi cũ giữ nguyên.
- `export(user, id)` (thợ chủ dự án, dự án ACTIVE, chỉ `kind manual` + `draft`): trong 1 transaction:
  `status: 'approved'`, `sentAt = respondedAt = exportedAt = now`, `applyApproved` → lấy milestone vừa tạo →
  tạo yêu cầu chuyển khoản qua hàm mới ở bước [3] (`projectId`, `milestoneId`, `amountVnd`, description
  `"Phát sinh #<seq>: <title ?? reason cắt 80 ký tự>"`, `createdBy = project.contractorId`) → lưu `transferRequestId`.
  Chưa cấu hình tài khoản (`VIETQR_*`) → `409` rõ lý do, **không** đổi gì (kiểm trước khi ghi).
- State machine: thêm `draft → approved` **chỉ cho kind manual** (kiểm trong `export`, bảng chung vẫn chặn items).
- Route `POST /v1/change-orders/:id/export`.
- `list`: mỗi phát sinh manual đã xuất có thêm `payment` = `{ requestId, code, status, amountVnd, receivedVnd, remainingVnd,
  overVnd, qrAmountVnd, bank, paidAt?, transactions: [{transactionAt, gateway, referenceCode?, providerTxId, content, amountVnd}] }`
  (chỉ giao dịch `matched`, theo giờ ngân hàng tăng dần).

### [3] Gateway: chuyển khoản gắn đợt thanh toán
- `bankTransfersService`: thêm `createForMilestone(s: Store, {...})` (dùng trong transaction của [2]; logic sinh mã/QR như `create`).
- Quyền xem: `get`, `qrSvg`, `receipt` cho phép **người tạo HOẶC người dùng xem được dự án** (`projectForUser`) khi yêu cầu có
  `projectId`. `cancel`, `assign`, `resolveOverpayment`, `simulate` giữ nguyên (chỉ thợ). Yêu cầu gắn đợt **không huỷ được**
  (`409`: huỷ thì sửa bằng phát sinh giảm).
- Trả đủ (`reconcile` ra `paid` lần đầu, yêu cầu có `milestoneId`): trong cùng transaction, đợt đó `due|overdue → confirmed`
  (`paidAt`, `confirmedAt` = giờ hiện tại, `paidNote` = `"Chuyển khoản <mã> (SePay)"`). Thêm vào `MILESTONE_TRANSITIONS`:
  `due: [..., 'confirmed']`, `overdue: [..., 'confirmed']` với chú thích "hệ thống, khi đối soát chuyển khoản đủ tiền".
  Thiếu → đợt giữ nguyên `due`.
- SSE: mọi sự kiện của yêu cầu có `projectId` publish thêm kênh `project:<projectId>`. Route mới
  `GET /v1/projects/:id/payment-events` (SSE như `/v1/bank-transfers/events`; ai xem được dự án thì nghe được).

### [4] Gateway: test
`test/change-order-qr.test.ts` (memory; thêm 1 lần chạy `pnpm test:pg` vì có migration):
tạo manual (thiếu nội dung → 400, số tiền ≤ 0 → 400), khách không thấy nháp, sửa nháp, xuất → `approved` + HĐ tăng + đợt
`Phát sinh #n` `due` + yêu cầu chuyển khoản đúng số tiền / mô tả + `payment` trong list (cả khách xem); khách lấy được
`qr.svg`, người lạ `404`; xuất lại → `409`; chưa cấu hình tài khoản → `409` và không có gì thay đổi; giả lập chuyển thiếu →
`partial`, QR bù, đợt vẫn `due`; chuyển nốt → `paid`, đợt `confirmed`, biên nhận PDF khách tải được; webhook gửi lại không cộng
trùng; phát sinh theo hạng mục cũ vẫn chạy như trước (test cũ xanh). SSE kênh dự án nhận sự kiện khi tiền vào.

### [5] Flutter: form + Xuất
- `change_orders_repository.dart`: `createManual`, `updateManual`, `export`, `qrSvg(requestId)` (bytes), `receipt(requestId)` (bytes),
  `paymentEvents(projectId)` (Stream sự kiện SSE: dio `ResponseType.stream`, tách khối `\n\n`, như trang test G4).
- Nút "Phát sinh mới" (thợ): bottom sheet 2 lựa chọn "Nhập số tiền" / "Theo hạng mục" (mở trang cũ).
- Form "Nhập số tiền" (trang hoặc dialog lớn, theo style form hiện có): Tiêu đề, Nội dung* (nhiều dòng), Ảnh (dùng lại widget
  đính ảnh mà `change_order_page.dart` đang dùng), Số tiền (định dạng `1.500.000`, hậu tố `đ`). Lưu nháp.
- Thẻ manual nháp: nút "Sửa", "Huỷ", **"Xuất & tạo QR"** → hộp xác nhận: "Khoản X đ sẽ cộng vào giá trị hợp đồng và hiện mã QR
  cho khách. Không cần khách duyệt." → gọi export → mở luôn khung QR.

### [6] Flutter: thẻ thanh toán + lịch sử + cập nhật tự động
- Thẻ manual đã xuất: tiêu đề (đậm) + nội dung + ảnh + số tiền; khối thanh toán:
  - chưa đủ: QR (SVG từ gateway, `flutter_svg`), ngân hàng, STK, chủ TK, nội dung chuyển `HD…` (nút chép), thanh tiến độ
    "Đã nhận X / Y", partial → nền **cam nhạt** + "Còn thiếu Z" + ghi chú "QR đã đổi sang phần còn thiếu";
  - đủ: nền **xanh nhạt** + "Đã thanh toán lúc …" + nút **"Tải biên nhận PDF"** (dùng `saveBytes` như `downloadPdf`);
    thừa → dòng "Thừa X";
  - **Lịch sử chuyển khoản**: mỗi giao dịch 1 dòng (giờ VN, ngân hàng, mã giao dịch, nội dung, số tiền), dòng nền xanh nhạt.
- Cả khách và thợ dùng chung thẻ (khách không có nút sửa / xuất).
- Tab nghe `paymentEvents` khi đang mở → có sự kiện thì tải lại danh sách (gom nhiều sự kiện liền nhau); rời tab thì huỷ.
  Mất kết nối → nối lại sau 3 giây.
- Trạng thái chip: manual đã xuất hiển thị theo thanh toán: "Chờ thanh toán" / "Trả một phần" / "Đã thanh toán"
  (không dùng nhãn "Đã duyệt").

### [7] Flutter: test
`apps/mobile/test/change_order_qr_test.dart` (repo giả): chọn "Nhập số tiền", thiếu nội dung → báo lỗi, lưu nháp; Xuất → hộp
xác nhận → gọi export; thẻ chưa trả có QR + nút chép mã; partial có "Còn thiếu"; paid có nền xanh + "Tải biên nhận PDF" +
lịch sử 2 dòng; khách không thấy nút Xuất. `flutter analyze` sạch.

### [8] Docs
- `state-machines.md`: phát sinh `manual: draft → approved (thợ Xuất, không cần khách duyệt — hung chốt 22/12/2026)`;
  đợt thanh toán `due|overdue → confirmed` (hệ thống, chuyển khoản đủ tiền).
- `business-table.md`: F3 thêm "phát sinh nhập số tiền", G4 đổi trạng thái "gắn phát sinh: QR + tự xác nhận".
- ADR-0011 thêm mục "Bổ sung 22/12/2026: gắn phát sinh nhập số tiền".
- OpenAPI: `POST /v1/projects/{id}/change-orders` (kind manual), `PUT`, `POST /v1/change-orders/{id}/export`,
  `payment` trong list, `GET /v1/projects/{id}/payment-events`, quyền khách ở `qr.svg` / `receipt.pdf`.

## 5. Test bắt buộc
Mục [4], [7]. Cuối cùng chạy `scripts/test-all.ps1` 1 lần (đổi API + migration) và `pnpm test:pg` của gateway.

## 6. Docs
Mục [8].

## 7. Tiêu chí xong
- [ ] Thợ tạo phát sinh nhập số tiền (nội dung bắt buộc, tiêu đề / ảnh tuỳ chọn), Xuất → QR ngay, không bước khách duyệt.
- [ ] Giá trị HĐ tăng, đợt "Phát sinh #n" sinh ra; chuyển đủ → đợt tự "Đã nhận", thẻ xanh, có biên nhận.
- [ ] Thiếu → QR bù; webhook gửi lại không cộng trùng; khách xem được QR / lịch sử / biên nhận, người lạ không.
- [ ] Thẻ tự cập nhật khi tiền vào (SSE), có lịch sử chuyển khoản từng dòng.
- [ ] Phát sinh theo hạng mục cũ chạy như trước; test cũ xanh; `test-all` xanh.

## 8. Ngoài phạm vi
Tài khoản nhận theo hồ sơ từng thợ; tiền mặt + bằng chứng; QR cho các đợt thanh toán thường (G1); phát sinh giảm có QR hoàn;
bỏ bước khách duyệt cho phát sinh theo hạng mục; gắn trang `/dev/bank-transfers` vào app.

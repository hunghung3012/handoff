# Máy trạng thái

Chỉ gateway được đổi trạng thái. Bước không có trong bảng → trả `409 INVALID_TRANSITION`.
Code: `services/gateway/src/shared/state-machine.ts` + bảng của từng module.

Khi hệ thống tự chuyển `sent → expired`, `upcoming → due` hoặc `due → overdue`, nếu yêu cầu khác
đã đổi trạng thái trước thì gateway đọc lại bản mới nhất và tiếp tục. Hai GET đồng thời đều có thể
trả 200. Với thao tác do người dùng bấm, trạng thái đã đổi khi ghi vẫn trả 409.

Theo [ADR-0026](../04-decisions/0026-on-behalf.md), T xác nhận thay KH phải là chủ dự án và gửi
`onBehalf` với ngày khách đồng ý. KH tự xác nhận không gửi trường này. Các mốc hệ thống vẫn lấy lúc bấm.

## Lời mời (`invite`)
| Từ | Sang | Ai | Điều kiện |
|---|---|---|---|
| pending | accepted | KH | SĐT/email đã xác thực khớp hồ sơ khách |
| pending | declined | KH | như trên |
| pending | revoked | T (chủ dự án) | |
| declined, revoked | pending | T | mời lại |

## Dự án (`project`)
`surveying → quoted → contracted → in_progress → acceptance → warranty → closed`, và `cancelled` từ mọi bước trước `contracted`.
Code: `services/gateway/src/modules/projects/projects.transitions.ts`. Ai đổi:
| Bước | Khi nào |
|---|---|
| surveying → quoted | thợ gửi báo giá đầu tiên |
| quoted → contracted | KH duyệt báo giá hoặc T thay KH với `onBehalf` (ghi `project.contract`, sinh lịch đợt thanh toán) |
| contracted → in_progress | thợ gửi ít nhất một dòng % tiến độ lần đầu. Ghi riêng nhật ký ở contracted, in_progress hoặc acceptance giữ nguyên trạng thái |
| in_progress → acceptance | tiến độ chung đạt 100% |
| acceptance → warranty | KH nhận bàn giao hoặc T thay KH với `onBehalf`, mọi punch item `closed`. Ghi `handedOverAt`, tính `warrantyUntil` từ mốc này và lưu `handoverOnBehalf` nếu T xác nhận |
| warranty → closed | thợ đóng dự án (không còn yêu cầu bảo hành đang xử lý) → đợt giữ lại bảo hành đến hạn |
| surveying, quoted → cancelled | thợ huỷ |

## Lịch thi công (F1 [6])

Thợ chủ dự án tạo và sửa lịch khi `contracted`, `in_progress` hoặc `acceptance`. Khách đã liên kết
xem lịch đã lưu. Mỗi lần đọc, xét theo thứ tự sau với ngày hiện tại ở `Asia/Ho_Chi_Minh`.

| Tình trạng | Điều kiện |
|---|---|
| `done` | Dòng báo giá đạt 100% trong tiến độ dự án, hoặc thợ đánh dấu xong việc tự thêm / phát sinh |
| `late` | Ngày kết thúc trước hôm nay |
| `doing` | Tiến độ lớn hơn 0 hoặc đã tới ngày bắt đầu |
| `todo` | Còn lại |

Không lưu tình trạng hay % riêng trên thanh. Đánh dấu xong, bỏ đánh dấu, tạo hoặc đổi lịch
đều giữ nguyên trạng thái dự án, % chung và các đợt thanh toán.

## Báo giá (`quote`)
| Từ | Sang | Ai |
|---|---|---|
| draft | sent | T |
| sent | approved | KH hoặc T thay KH với `onBehalf` |
| sent | rejected | KH |
| sent | revision_requested | KH yêu cầu sửa hoặc T bấm Sửa (`revisedBy: contractor`) |
| sent | expired | HT (quá hạn) |
| revision_requested, rejected, expired | draft (version mới) | T |
| approved | superseded | HT (khi bản khác được duyệt; thực tế không xảy ra sau khi đã có HĐ) |

Approved là **bất biến**. *(App cũ: ProposalStatus; OCE: snapshot)*

Chi tiết (code `services/gateway/src/modules/quotes/quotes.service.ts`):
- Mỗi dự án chỉ 1 báo giá đang mở (`draft` | `sent`); có bản `approved` rồi thì không lập mới (thay đổi = phát sinh).
- Chỉ `draft` sửa được (mức giá, điều khoản, đổi dự toán). Khách không thấy `draft`.
- T bấm Sửa bản `sent` qua `revise` không cần `onBehalf`. Gateway chuyển bản cũ sang `revision_requested`
  và tạo nháp mới trong một giao dịch. Khách vẫn xem được bản cũ. Duyệt và Sửa cùng lúc chỉ một bên thành công, bên kia nhận 409.
- "Sửa lại" (`revise`) từ `revision_requested | rejected | expired` tạo **bản mới** version + 1 ở `draft` (`previousId` trỏ bản cũ); bản cũ giữ nguyên.
- `expired`: kiểm tra mỗi lần đọc/thao tác, quá `validUntil` (= gửi + `validDays`) thì chuyển.
- Duyệt: lưu `snapshotHash` = sha256 của (dòng, tổng, mức giá, điều khoản, giá trị, version, thời hạn); `GET /v1/quotes/{id}/verify` kiểm tra lại.

## Phát sinh (`change_order`)
`draft → sent → approved | rejected`, `draft|sent → cancelled`. Chỉ approved cộng vào giá trị HĐ.
KH hoặc T thay KH với `onBehalf` được duyệt bản `sent`. Chỉ KH được từ chối.
Chỉ lập khi dự án `contracted | in_progress | acceptance`; chỉ `draft` sửa được; khách không thấy `draft`.
Duyệt: `project.contract.totalVnd` = ký + Σ phát sinh đã duyệt (estimator `/contract/value`); phát sinh **tăng** sinh 1 đợt thu riêng đến hạn ngay,
phát sinh **giảm** trừ vào các đợt chưa trả theo quy tắc bên dưới. Hạng mục phát sinh chưa tính vào % tiến độ.
**Phát sinh nhập số tiền** (`kind = manual`, G4): `draft → approved` khi thợ bấm **Xuất**, không qua khách duyệt (hung chốt
22/12/2026); `send` / `approve` không áp dụng. Xuất = cộng HĐ + đợt thu "Phát sinh #n" + yêu cầu chuyển khoản VietQR gắn đợt
(cùng 1 transaction; chưa cấu hình tài khoản nhận → 409, không ghi gì).
Code: `services/gateway/src/modules/change-orders/change-orders.service.ts`.

## Đợt thanh toán (`payment_milestone`)
`upcoming → due → client_paid → confirmed`, `due → overdue → client_paid`.
`upcoming → due` khi tới mốc: `signing` (ký), `progress` (% chung ≥ mốc), `status` (dự án tới trạng thái, vd. `closed` cho đợt giữ bảo hành).
`due → overdue` sau 7 ngày (kiểm tra mỗi lần đọc). Khách `client_paid`, thợ `confirmed` (xác nhận tay chỉ từ `client_paid`).
T xác nhận thay KH qua `pay` có `onBehalf` đi `due | overdue → client_paid → confirmed` trong một giao dịch.
Không áp dụng với đợt `upcoming`. Route `confirm` vẫn chỉ nhận `client_paid`.
Nếu đợt thuộc phát sinh đã có `transferRequestId` (G4), thợ gọi `pay` với `onBehalf` nhận 409
và được nhắc ghi tiền ở thẻ thanh toán phát sinh. Khách vẫn tự báo đã trả qua `pay` như trước.
`due | overdue → confirmed` do **hệ thống** thực hiện khi yêu cầu G4 gắn đợt lần đầu đạt `paid`, trong cùng transaction
với thao tác khớp chuyển khoản (webhook hoặc thợ gán tay) hay ghi tiền mặt. Khách không cần xác nhận thêm.
`upcoming | due | overdue → waived` khi phát sinh giảm (F3) trừ đợt về 0 đồng. Phát sinh giảm đã duyệt trừ vào các đợt
**chưa trả**: đợt thường từ đợt sau về trước, rồi đợt giữ bảo hành; đợt giữ `originalAmountVnd` + `adjustments[]`.
Các đợt chưa trả không đủ → `changeOrder.deduction.refundVnd` là tiền thợ hoàn cho khách (ngoài app).
Code: `services/gateway/src/modules/payments/payments.service.ts`.

## Yêu cầu chuyển khoản (`transfer_request`, G4)
`pending → partial | paid | cancelled`, `partial → paid`.
Estimator `/payments/reconcile` đối soát tất cả giao dịch `matched`, gồm chuyển khoản và tiền mặt. Gateway cập nhật trạng thái
theo kết quả đó. Thợ chỉ huỷ được yêu cầu `pending` chưa gắn đợt thu.
- Nhận chưa đủ → `partial`. Mỗi lần nhận thêm mà vẫn thiếu, gateway cập nhật QR mặc định theo phần còn thiếu, giữ nguyên mã.
  Chọn số tiền riêng cho QR không đổi trạng thái hay QR đã lưu.
- Nhận đủ hoặc dư → `paid`. Dư → `overpayment` (sổ tiền thừa) `open → refunded | credited` do thợ ghi;
  khách chuyển thêm sau khi đã xử lý → mở lại `open` với số thừa mới.
- Biên nhận PDF chỉ lập khi `paid`.

### Giao dịch (`bank_transaction`, G4)
- **Chuyển khoản** khớp mã → `matched`. Tiền vào chưa khớp → `unmatched`, thợ gán tay → `matched`.
  Tiền ra hoặc tài khoản khác → `ignored`. Nhờ 2 khoá duy nhất `(provider, providerTxId)` và `(accountNumber, referenceCode)` (giao dịch SePay), hệ thống chỉ ghi tiền một lần dù webhook gửi lại hay SePay đồng bộ lại với id khác.
- **Tiền mặt** (`provider = cash`) chỉ áp dụng cho phát sinh nhập số tiền. Chỉ thợ đã tạo yêu cầu được ghi khi yêu cầu đang `pending` hoặc `partial`.
  Giao dịch có ngay `direction = in`, `match = matched` và bằng chứng (ghi chú hoặc ảnh dự án loại `payment`).
  Mặc định nhận toàn bộ phần còn thiếu, hoặc nhập từ 1 đồng đến phần còn thiếu. Gateway kiểm tra lại sau khi khoá yêu cầu.
- Sau khi ghi thành công, mỗi giao dịch khớp với phát sinh tạo một tin hệ thống cho cả hai bên. Lỗi gửi tin không
  đảo ngược giao dịch. Xem [ADR-0011](../04-decisions/0011-vietqr-bank-transfer-webhook.md).

Code: `services/gateway/src/modules/bank-transfers/bank-transfers.service.ts`.

## Số đo (`measurement`)
`processing → awaiting_confirmation → confirmed`, `processing → failed`. Sửa sau `confirmed` = bản mới.
Nhập tay tạo thẳng ở `awaiting_confirmation` (vẫn phải xác nhận). Chỉ sửa phòng/số đo khi dự án `surveying` | `quoted`.
Code: `services/gateway/src/modules/rooms/rooms.service.ts`.

## Ảnh phòng lát lại trong chat (tin `image`, C5)
`generating → done | failed`. Gateway vẽ nền qua assistant `/images/generate`, đẩy trạng thái qua socket của thợ. `generating` quá 5 phút hiển thị
như `failed`. "Vẽ lại" / "Thử lại" / chỉnh bằng chữ tạo **tin mới** `generating` (không sửa tin cũ). Code: `services/gateway/src/modules/assistant/retexture.ts`.

## Xem trước vật liệu (`preview`, C3)
`processing → done | failed`. Job nền gọi vision `/retexture`; `done` có ảnh trước/sau (ảnh dự án kind `preview`).
Thợ chủ hoặc khách đã chấp nhận tạo được. Chỉ để xem: không đổi dự toán, báo giá.
Code: `services/gateway/src/modules/previews/previews.service.ts`.

## Ảnh tình trạng phòng (`room_condition_photo`, B6)
`processing → done | failed`, `failed → processing` (thợ bấm thử lại). Hàng đợi chạy vision `/wall-condition` từng ảnh.
`processing` quá 15 phút (gateway khởi động lại) được coi là `failed`. Bỏ ảnh = đặt `removedAt` (không xoá bản ghi).
Tình trạng khu vực (`room_condition`): `confirmedAt` đặt khi thợ xác nhận, xoá khi thêm ảnh mới (phải xác nhận lại).
AI dự toán chỉ đọc khi có `confirmedAt`. Code: `services/gateway/src/modules/room-conditions/`.

## Yêu cầu bảo hành (`warranty_claim`, H3)
`open → accepted → resolved → closed`, `open → rejected`, `resolved → accepted` (khách: chưa đạt, `reopenCount`+1).
Khách tạo khi dự án `warranty` và chưa quá `warrantyUntil`; thợ nhận (hẹn `visitAt`) / từ chối (bắt buộc lý do) /
báo đã xử lý; khách `closed` hoặc mở lại. Còn yêu cầu `open | accepted | resolved` thì thợ **chưa đóng dự án** được.
Code: `services/gateway/src/modules/warranty/warranty.service.ts`.

## Punch item
`open → fixed → closed`, `fixed → open` (khách mở lại). Khách ghi khi dự án `in_progress | acceptance`; thợ `fixed`, khách `closed` / mở lại.
Code: `services/gateway/src/modules/acceptance/acceptance.service.ts`.

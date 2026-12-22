# Máy trạng thái

Chỉ gateway được đổi trạng thái. Bước không có trong bảng → trả `409 INVALID_TRANSITION`.
Code: `services/gateway/src/shared/state-machine.ts` + bảng của từng module.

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
| quoted → contracted | khách duyệt báo giá (ghi `project.contract`, sinh lịch đợt thanh toán) |
| contracted → in_progress | thợ cập nhật tiến độ lần đầu |
| in_progress → acceptance | tiến độ chung đạt 100% |
| acceptance → warranty | khách nhận bàn giao, mọi punch item `closed` (ghi `handedOverAt`, `warrantyUntil` = + `warrantyMonths`) |
| warranty → closed | thợ đóng dự án (không còn yêu cầu bảo hành đang xử lý) → đợt giữ lại bảo hành đến hạn |
| surveying, quoted → cancelled | thợ huỷ |

## Báo giá (`quote`)
| Từ | Sang | Ai |
|---|---|---|
| draft | sent | T |
| sent | approved / rejected / revision_requested | KH |
| sent | expired | HT (quá hạn) |
| revision_requested, rejected, expired | draft (version mới) | T |
| approved | superseded | HT (khi bản khác được duyệt; thực tế không xảy ra sau khi đã có HĐ) |

Approved là **bất biến**. *(App cũ: ProposalStatus; OCE: snapshot)*

Chi tiết (code `services/gateway/src/modules/quotes/quotes.service.ts`):
- Mỗi dự án chỉ 1 báo giá đang mở (`draft` | `sent`); có bản `approved` rồi thì không lập mới (thay đổi = phát sinh).
- Chỉ `draft` sửa được (mức giá, điều khoản, đổi dự toán). Khách không thấy `draft`.
- "Sửa lại" (`revise`) từ `revision_requested | rejected | expired` tạo **bản mới** version + 1 ở `draft` (`previousId` trỏ bản cũ); bản cũ giữ nguyên.
- `expired`: kiểm tra mỗi lần đọc/thao tác, quá `validUntil` (= gửi + `validDays`) thì chuyển.
- Duyệt: lưu `snapshotHash` = sha256 của (dòng, tổng, mức giá, điều khoản, giá trị, version, thời hạn); `GET /v1/quotes/{id}/verify` kiểm tra lại.

## Phát sinh (`change_order`)
`draft → sent → approved | rejected`, `draft|sent → cancelled`. Chỉ approved cộng vào giá trị HĐ.
Chỉ lập khi dự án `contracted | in_progress | acceptance`; chỉ `draft` sửa được; khách không thấy `draft`.
Duyệt: `project.contract.totalVnd` = ký + Σ phát sinh đã duyệt (estimator `/contract/value`); phát sinh **tăng** sinh 1 đợt thu riêng đến hạn ngay,
phát sinh **giảm** chỉ giảm giá trị HĐ (chưa tự trừ vào đợt còn lại). Hạng mục phát sinh chưa tính vào % tiến độ.
**Phát sinh nhập số tiền** (`kind = manual`, G4): `draft → approved` khi thợ bấm **Xuất**, không qua khách duyệt (hung chốt
22/12/2026); `send` / `approve` không áp dụng. Xuất = cộng HĐ + đợt thu "Phát sinh #n" + yêu cầu chuyển khoản VietQR gắn đợt
(cùng 1 transaction; chưa cấu hình tài khoản nhận → 409, không ghi gì).
Code: `services/gateway/src/modules/change-orders/change-orders.service.ts`.

## Đợt thanh toán (`payment_milestone`)
`upcoming → due → client_paid → confirmed`, `due → overdue → client_paid`.
`upcoming → due` khi tới mốc: `signing` (ký), `progress` (% chung ≥ mốc), `status` (dự án tới trạng thái, vd. `closed` cho đợt giữ bảo hành).
`due → overdue` sau 7 ngày (kiểm tra mỗi lần đọc). Khách `client_paid`, thợ `confirmed` (xác nhận tay chỉ từ `client_paid`).
`due | overdue → confirmed`: **hệ thống**, khi yêu cầu chuyển khoản gắn đợt (G4) đối soát lần đầu ra `paid` (cùng transaction với webhook).
`upcoming | due | overdue → waived` khi phát sinh giảm (F3) trừ đợt về 0 đồng. Phát sinh giảm đã duyệt trừ vào các đợt
**chưa trả**: đợt thường từ đợt sau về trước, rồi đợt giữ bảo hành; đợt giữ `originalAmountVnd` + `adjustments[]`.
Các đợt chưa trả không đủ → `changeOrder.deduction.refundVnd` là tiền thợ hoàn cho khách (ngoài app).
Code: `services/gateway/src/modules/payments/payments.service.ts`.

## Yêu cầu chuyển khoản (`transfer_request`, G4)
`pending → partial | paid | cancelled`, `partial → paid`.
Chỉ hệ thống đổi theo đối soát (estimator `/payments/reconcile`: tổng giao dịch đã khớp so với số yêu cầu); thợ chỉ huỷ khi `pending`.
- Chuyển thiếu → `partial`, `qrPayload` đổi sang QR mới đúng phần còn thiếu (`qrAmountVnd`), cùng mã nội dung.
- Chuyển đủ hoặc dư → `paid`. Dư → `overpayment` (sổ tiền thừa) `open → refunded | credited` do thợ ghi;
  khách chuyển thêm sau khi đã xử lý → mở lại `open` với số thừa mới.
- Biên nhận PDF chỉ lập khi `paid`.
Giao dịch ngân hàng (`bank_transaction`): `unmatched → matched` (tự khớp mã, hoặc thợ gán tay), `ignored` (tiền ra / tài khoản khác).
(provider, providerTxId) duy nhất: webhook gửi lại không cộng tiền lần nữa. [ADR-0011](../04-decisions/0011-vietqr-bank-transfer-webhook.md).
Code: `services/gateway/src/modules/bank-transfers/bank-transfers.service.ts`.

## Số đo (`measurement`)
`processing → awaiting_confirmation → confirmed`, `processing → failed`. Sửa sau `confirmed` = bản mới.
Nhập tay tạo thẳng ở `awaiting_confirmation` (vẫn phải xác nhận). Chỉ sửa phòng/số đo khi dự án `surveying` | `quoted`.
Code: `services/gateway/src/modules/rooms/rooms.service.ts`.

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

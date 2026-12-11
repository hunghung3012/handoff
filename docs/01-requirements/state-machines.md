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

## Báo giá (`quote`)
| Từ | Sang | Ai |
|---|---|---|
| draft | sent | T |
| sent | approved / rejected / revision_requested | KH |
| sent | expired | HT (quá hạn) |
| revision_requested, rejected, expired | draft (version mới) | T |
| approved | superseded | HT (khi bản khác được duyệt; thực tế không xảy ra sau khi đã có HĐ) |

Approved là **bất biến**. *(App cũ: ProposalStatus; OCE: snapshot)*

## Phát sinh (`change_order`)
`draft → sent → approved | rejected`, `draft|sent → cancelled`. Chỉ approved cộng vào giá trị HĐ.

## Đợt thanh toán (`payment_milestone`)
`upcoming → due → client_paid → confirmed`, `due → overdue → client_paid`.

## Số đo (`measurement`)
`processing → awaiting_confirmation → confirmed`, `processing → failed`. Sửa sau `confirmed` = bản mới.
Nhập tay tạo thẳng ở `awaiting_confirmation` (vẫn phải xác nhận). Chỉ sửa phòng/số đo khi dự án `surveying` | `quoted`.
Code: `services/gateway/src/modules/rooms/rooms.service.ts`.

## Punch item
`open → fixed → closed`, `fixed → open` (khách mở lại).

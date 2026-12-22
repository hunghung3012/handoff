# Kế hoạch: lưu địa điểm khi thợ ghi "Đã nhận tiền mặt"

- Mã nghiệp vụ: G4 · Nhánh: `feature/G4-cash-location` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md). Nối tiếp [`G4-cash-partial-notify.md`](G4-cash-partial-notify.md) (đã trên main).

## 1. Mục tiêu
Hộp "Đã nhận tiền mặt" có thêm **Địa điểm nhận tiền** (bằng chứng):
- Mở hộp → tự lấy **vị trí hiện tại** của máy (`LocationService.current()`) → đổi ra địa chỉ (`GeocodingRepository.reverse`) → hiện
  "📍 <địa chỉ>" + nút **"Đổi"** mở màn chọn vị trí sẵn có (`pickLocation(context, initial: …)`) và nút **"Bỏ"**.
- **Không bắt buộc.** Máy không cho quyền / lỗi / đang lấy chưa xong → vẫn ghi tiền được (hiện "Không lấy được vị trí · Chọn trên bản đồ").
- Địa điểm hiện ở: dòng lịch sử tiền mặt (dòng phụ "📍 …"), chi tiết tin chat thanh toán khi xổ ra, biên nhận PDF (cột Nội dung của dòng
  tiền mặt thêm "Tại: …").

## 2. Phạm vi
Được sửa: gateway `modules/{bank-transfers,change-orders,chats}/`, `store/types.ts` (chỉ kiểu, `proof` là jsonb nên **không cần migration**),
`test/`; estimator `documents.py` + test; Flutter `features/change_orders/`, `features/direct_chat/` (thẻ thanh toán), test; OpenAPI.
Không thêm thư viện, không đổi `core/maps`.

## 3. Hiện trạng code
| File | Đang làm gì |
|---|---|
| `gateway/src/geo/place.ts` | `Place` (lat, lng, addressText, provider…), `PlaceInput` (zod), `toPlace()` — đang dùng cho vị trí dự án / văn phòng. |
| `gateway/.../bank-transfers.service.ts` | `CashBody` `{ full, amountVnd?, note?, photoIds }`, `recordCash` lưu `proof { photoIds, note, recordedBy }`, gọi `notifyTransaction` → tin chat (`SystemPayload` có `note`). |
| `gateway/.../change-orders.service.ts` `paymentFor` | dòng tiền mặt trả `method, note, photos`. |
| `apps/mobile/.../core/maps/` | `LocationService.current()`, `GeocodingRepository.reverse()`, `pickLocation()`, `Place`. |
| `apps/mobile/.../change_orders/cash_payment_dialog.dart` | Hộp tiền mặt (toàn bộ / một phần, ghi chú, ảnh). |

## 4. Các bước
### [1] Gateway
- `CashBody.location: PlaceInput.optional()`; `recordCash` lưu `proof.location = toPlace(...)`; kiểu `proof.location?: Place`.
- `paymentFor` dòng tiền mặt thêm `location`; `SystemPayload.location?: { lat, lng, addressText }` (chỉ tiền mặt) đưa vào tin chat.
- Receipt gửi `location_text` (addressText) cho giao dịch tiền mặt.
- Test (thêm vào `test/change-order-cash-notify.test.ts`): ghi tiền mặt có location → list có location, tin chat có location; location sai
  dạng → 400; không gửi location vẫn ghi được.
### [2] Estimator
`ReceiptTx.location_text: str | None = None`; dòng tiền mặt có thì cột Nội dung thêm dòng "Tại: …". Test `test_documents.py`.
### [3] Flutter
- Repository `recordCash(..., Place? location)` gửi `location: {lat, lng, addressText, provider?}` đúng dạng `PlaceInput`.
- `cash_payment_dialog.dart`: khối địa điểm như mục 1 (lấy qua `getIt<LocationService>()` / `getIt<GeocodingRepository>()`; inject được để test).
- Lịch sử tiền mặt: dòng "📍 <địa chỉ>"; tin chat thanh toán khi xổ: dòng "📍 <địa chỉ>". **Bấm vào địa chỉ → mở hộp bản đồ** có ghim tại điểm
  đó (dùng lại widget bản đồ sẵn có trong `core/maps`, vd. `AppMap` / `PlacePreview`; chỉ xem, không sửa) + địa chỉ + nút Đóng (hung chốt 22/12).
- Test: dialog có vị trí giả → gửi đúng location; lỗi vị trí → vẫn gửi được, không có location; "Bỏ" → không gửi; lịch sử + chat hiện địa chỉ.
### [4] Docs
OpenAPI `/cash` thêm `location`; `business-table.md` G4 thêm "địa điểm nhận tiền mặt".

## 5. Test bắt buộc
Gateway `pnpm test` + `pnpm test:pg` (Claude chạy pg), estimator `uv run pytest`, Flutter `flutter analyze` + `flutter test`.

## 6. Tiêu chí xong
- [ ] Hộp tiền mặt tự điền vị trí hiện tại, đổi được trên bản đồ, bỏ được; không có quyền vị trí vẫn ghi tiền.
- [ ] Địa điểm hiện ở lịch sử, tin chat xổ ra, biên nhận PDF; bấm địa chỉ (lịch sử / chat) mở bản đồ có ghim.

## 7. Ngoài phạm vi
Bắt buộc vị trí (hung chốt không bắt buộc); kiểm tra vị trí có gần công trình không; bản đồ nhúng sẵn trong dòng lịch sử (chỉ mở khi bấm).

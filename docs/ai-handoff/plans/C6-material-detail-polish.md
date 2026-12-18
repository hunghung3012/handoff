# Kế hoạch: Làm gọn màn chi tiết vật liệu + khoá ô giá khi thêm từ Sở XD

- Mã nghiệp vụ: C6 · Nhánh: `fix/C6-material-detail-polish` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md). Chỉ Flutter, không đổi API.

## 1. Mục tiêu (người dùng thấy gì)
1. **Chi tiết vật liệu** (tab Vật tư → bấm 1 vật liệu) trông như các màn khác của app: ảnh to ở đầu (chưa có ảnh thì ô
   xám có biểu tượng + nút "Thêm ảnh"), tên đậm, giá nổi bật `194.000 đ / m2` kèm chip nguồn giá (và chip "Giá cũ > 90
   ngày" nếu quá hạn); các thuộc tính thành bảng **nhãn · giá trị** (Nhóm, Mã SP, Hãng, Quy cách, Màu, Xuất xứ, Nhà cung
   cấp, Ngày báo giá, Ghi chú; trống thì không hiện dòng); Lịch sử giá và Đang dùng trong dự toán mỗi phần 1 thẻ trắng.
2. **Thêm từ Sở XD**: ô Giá trong form **khoá** (chỉ đọc, chữ xám), dưới ô có chú thích
   "Giá công bố Sở XD, lấy từ hệ thống. Muốn dùng giá khác: thêm xong bấm Sửa." Thêm tay / sửa vật liệu vẫn sửa giá được.

## 2. Phạm vi
Được sửa: `apps/mobile/lib/src/features/catalog/presentation/material_detail_screen.dart`,
`apps/mobile/lib/src/features/catalog/presentation/material_form_dialog.dart` (chỉ ô giá khi `catalogItem != null`),
test `apps/mobile/test/material_detail_test.dart`, `apps/mobile/test/materials_manager_test.dart`.
Không được sửa: gateway, API, các màn khác, `common/`.

## 3. Hiện trạng code
| File | Đang làm gì |
|---|---|
| `material_detail_screen.dart` | `ListView` các `Text` trơn: tên (`headlineSmall`), rồi từng giá trị thuộc tính không nhãn (dòng ~100–106), giá, 3 nút Sửa / Xoá / Đổi ảnh, "Lịch sử giá" (`_PriceTile`, có ▲▼ %), "Đang dùng trong dự toán" (`ListTile`). Không hiện ảnh dù `material.photoUrl` có. |
| `material_form_dialog.dart` | `catalogItem` (thêm từ Sở XD) điền sẵn, `_price` = `catalogItem.unitPrice` nhưng ô `mm-price` vẫn sửa được; khi lưu gửi `fromCatalogId` → server bỏ giá app gửi, lưu giá công bố. |
| `domain/material.dart` | `MaterialItem` (`photoUrl`, `code`, `brand`, `spec`, `color`, `origin`, `supplier`, `quotedAt`, `note`, `priceSource`, `category`), `isStalePrice`, `priceSourceLabel`. |
| `materials_tab.dart` `_MyMaterialTile` | Mẫu hiển thị ảnh + chip nguồn giá (`_Pill`) đang dùng ở danh sách: tái dùng cách trình bày (màu chip) cho khớp. |

## 4. Các bước (mỗi bước 1 commit)

### [1] Màn chi tiết vật liệu
- Đầu màn: ảnh `AspectRatio(16/10)` bo góc 16 (`Image.network(photoUrl, fit: cover)`); không có ảnh → ô
  `surfaceContainerHighest` + icon `image_outlined` + nút "Thêm ảnh" (gọi `_photo` sẵn có).
- Tên (đậm, 20) · nhóm (xám) · giá lớn màu primary `vnd(giá) / đơn vị` · `Wrap` chip nguồn giá + chip giá cũ (cùng màu với
  `_MyMaterialTile`).
- Thẻ "Thông tin": các dòng `Row(nhãn 110 px xám | giá trị)` cho Nhóm, Mã SP, Hãng, Quy cách, Màu, Xuất xứ, Nhà cung cấp,
  Ngày báo giá (dd/mm/yyyy), Ghi chú; trống thì bỏ dòng. Hàng nút Sửa / Xoá / Đổi ảnh đặt trong AppBar (`actions`: icon
  bút, icon thùng rác) hoặc cuối thẻ, không để trơn giữa màn.
- Thẻ "Lịch sử giá" và thẻ "Đang dùng trong dự toán": `Card` riêng, tiêu đề `titleMedium`; giữ `_PriceTile` và ▲▼ %
  (▲ đỏ, ▼ xanh).
- Doc comment `/// C6 [1]: …`.
- Test (`material_detail_test.dart`): có `photoUrl` → có `Image`; không có → có nút "Thêm ảnh"; nhãn "Hãng" và giá trị hiện
  cùng dòng; thuộc tính trống không hiện nhãn; test cũ (lịch sử giá, usedIn) vẫn xanh.

### [2] Khoá ô giá khi thêm từ Sở XD
- `material_form_dialog.dart`: `catalogItem != null` → `TextField` giá `readOnly: true`, `enabled` giữ true để copy được,
  màu chữ `outline`, `helperText` = chú thích ở mục 1.2 (cho `helperMaxLines: 2`). Thêm tay / sửa: như cũ.
- Test (`materials_manager_test.dart`): mở form từ Sở XD → ô `mm-price` `readOnly` + thấy chú thích; form thêm tay → sửa
  được.

## 5. Test bắt buộc
Như từng bước; `flutter analyze` sạch; `scripts/test-all.ps1` xanh. Chụp màn chi tiết (có và không ảnh) + form thêm từ
Sở XD, đính trong báo cáo.

## 6. Docs
`docs/03-services/mobile.md` mục catalog: 1 câu "chi tiết vật liệu: ảnh, bảng thuộc tính, lịch sử giá; thêm từ Sở XD khoá ô giá".

## 7. Tiêu chí xong
- [ ] Chi tiết vật liệu có ảnh / ô thêm ảnh, giá nổi bật + chip, bảng nhãn · giá trị, 2 thẻ lịch sử giá và dự toán.
- [ ] Thêm từ Sở XD: ô giá khoá + chú thích; thêm tay / sửa vẫn sửa giá được.
- [ ] test-all xanh, ảnh trong báo cáo; diff chỉ ở file mục 2.

## 8. Ngoài phạm vi
Biểu đồ giá, so sánh nhà cung cấp, đổi API thêm từ Sở XD.

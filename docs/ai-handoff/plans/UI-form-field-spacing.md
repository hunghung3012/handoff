# Kế hoạch: Khoảng cách giữa các ô nhập trong form / hộp thoại

- Mã nghiệp vụ: UI · Nhánh: `fix/UI-form-field-spacing` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md). Chỉ Flutter → test: `flutter analyze` + `flutter test` (không test-all).

## 1. Mục tiêu (người dùng thấy gì)
Ô nhập có viền (theme dùng `OutlineInputBorder`) đang **dính sát nhau**: nhãn nổi của ô dưới ("Tên khu vực") đè lên viền
ô trên ("Loại khu vực"). Ví dụ hung chụp: hộp thoại **Thêm khu vực** (tab Khu vực). Sau việc này: mọi form / hộp thoại
có ≥ 2 ô nhập liền nhau đều cách nhau **12 px** (đều nhau trong cả app), ô cuối cách nút Huỷ / Lưu như hiện tại.

## 2. Phạm vi
Được sửa: các file liệt kê ở mục 3 (chỉ thêm khoảng cách giữa ô, không đổi logic / thứ tự / chữ) và file khác cùng lỗi nếu
tìm thấy khi rà (ghi tên vào báo cáo). Có thể thêm 1 hằng `UIConst.fieldGap = 12` vào `common/constants/ui_const.dart`.
Không được sửa: theme chung (`common/theme/`), widget dùng chung khác, logic, gateway.

## 3. Hiện trạng code
Quét tự động (ô nhập `TextField` / `TextFormField` / `DropdownButtonFormField` / `AppTextField` liền nhau, giữa không có
`SizedBox` / `Padding` / `spacing`), số chỗ nghi lỗi:

| File | Số chỗ |
|---|---|
| `features/catalog/presentation/material_form_dialog.dart` | 10 (form thêm / sửa vật liệu: 11 ô liền nhau) |
| `features/rooms/presentation/rooms_tab.dart` | 8 (hộp thoại Thêm / Sửa khu vực, nhập số đo tay, cửa…) |
| `features/estimates/presentation/estimate_builder_screen.dart` | 3 |
| `features/assistant/presentation/proposal_editor_screen.dart` | 2 |
| `features/auth/presentation/dev_login_screen.dart` | 2 |
| `features/acceptance/review_section.dart` | 1 |
| `features/auth/presentation/login_screen.dart` | 1 |
| `features/catalog/presentation/material_picker_screen.dart` | 1 |
| `features/change_orders/change_order_page.dart` | 1 |
| `features/projects/presentation/widgets/new_project_sheet.dart` | 1 |
| `features/quotes/presentation/quote_detail_screen.dart` | 1 |

Quét là thô: có chỗ thật ra nằm ở 2 khối khác nhau (không lỗi) → mở từng chỗ xem; chỗ nào không lỗi thì bỏ qua và ghi lý
do 1 dòng trong báo cáo. Ngoài danh sách, rà thêm mọi `AlertDialog` / bottom sheet có ≥ 2 ô nhập
(`grep -rn "AlertDialog\|AppBottomSheet\|showModalBottomSheet" lib`).

## 4. Các bước (mỗi bước 1 commit)

### [1] Thêm khoảng cách 12 px giữa các ô
- Cách làm ưu tiên: `Column(spacing: UIConst.fieldGap, …)` (Flutter đã hỗ trợ `spacing` cho `Column`) khi cả cột chỉ
  là ô nhập; cột trộn ô nhập với chữ / nút thì chèn `SizedBox(height: UIConst.fieldGap)` giữa 2 ô liền nhau.
- Ô trong `Row` (2 ô cạnh nhau, vd. Dài / Rộng / Cao) cách ngang 12 (`Row(spacing: 12)` hoặc `SizedBox(width: 12)`).
- Không đổi padding ngoài của hộp thoại, không đổi cỡ chữ / màu.
- Test: thêm 1 test widget cho **hộp thoại Thêm khu vực** (`rooms_tab_test.dart`): khoảng cách dọc giữa đáy ô "Loại khu
  vực" và đỉnh ô "Tên khu vực" ≥ 10 px (`tester.getRect` của 2 `InputDecorator`); 1 test tương tự cho
  `MaterialFormDialog` (ô Tên sản phẩm và Hãng). Test cũ phải xanh.

### [2] Báo cáo
Chụp **trước / sau** hộp thoại Thêm khu vực và form Thêm vật liệu (cỡ điện thoại 400 px), đính trong
`reports/UI-form-field-spacing.md`, kèm bảng: file · số chỗ đã sửa · chỗ bỏ qua (lý do).

## 5. Test bắt buộc
`flutter analyze` sạch, `flutter test` xanh. Không chạy test-all.

## 7. Tiêu chí xong
- [ ] Hộp thoại Thêm khu vực và form vật liệu: các ô cách nhau 12 px, nhãn nổi không đè viền.
- [ ] Đã rà hết các file mục 3 + các hộp thoại / bottom sheet khác; báo cáo liệt kê đủ.
- [ ] Diff chỉ thêm khoảng cách (và hằng `fieldGap`), không đổi logic.

## 8. Ngoài phạm vi
Đổi kiểu viền ô nhập, đổi theme, sắp xếp lại form.

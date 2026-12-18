# Báo cáo: UI-form-field-spacing

Nhánh: `fix/UI-form-field-spacing` (đã push, chưa merge) · Base: `931621a`

## Commit theo bước

- [1] `ca4056b` fix(UI): [1] giãn khoảng cách giữa các ô nhập

## Test

`flutter analyze` sạch · `flutter test` 124 test đạt. Không chạy test-all theo phạm vi Flutter. Bộ test có cảnh báo thao tác chạm ở một số test cũ, kết quả cuối vẫn đạt.

## Tiêu chí xong

- [x] Hộp thoại Thêm khu vực và form vật liệu: các ô cách nhau 12 px, nhãn nổi không đè viền.
- [x] Đã rà hết các file mục 3 + các hộp thoại / bottom sheet khác; báo cáo liệt kê đủ.
- [x] Diff chỉ thêm khoảng cách (và hằng `fieldGap`), không đổi logic.

## Kết quả rà soát

Số chỗ dưới đây tính theo khoảng cách giữa hai ô, kể cả khoảng cách ngang được chỉnh về 12 px.

| File | Số chỗ sửa | Chỗ bỏ qua / lý do |
|---|---:|---|
| catalog/presentation/material_form_dialog.dart | 10 | Không |
| rooms/presentation/rooms_tab.dart | 6 | 1 giữa loại và tên, 3 ở Thêm cửa, 2 giữa kích thước. Các khối ảnh và nút không phải ô nhập liền nhau. |
| estimates/presentation/estimate_builder_screen.dart | 7 | 4 ở ghi đè giá, 2 giữa các ô phần trăm và 1 trước tên phương án. |
| assistant/presentation/proposal_editor_screen.dart | 2 | Ô vật liệu chỉ hiện khi chọn công việc. |
| auth/presentation/dev_login_screen.dart | 2 | Chỉ hiện hai khoảng cách khi chọn khách hàng. |
| acceptance/review_section.dart | 0 | Chỉ có một ô chữ; các phần chấm sao là nút chọn, không phải ô nhập có viền. |
| auth/presentation/login_screen.dart | 1 | Giữa SĐT và OTP khi hiện OTP. |
| catalog/presentation/material_picker_screen.dart | 1 | Giữa hai ô khoảng giá. |
| change_orders/change_order_page.dart | 0 | Hộp thêm dòng chỉ có một ô khối lượng; các mục trước đó là nút chọn. |
| projects/presentation/widgets/new_project_sheet.dart | 0 | Tên và địa chỉ có nhãn riêng, đã có khoảng đệm giữa các khối. |
| quotes/presentation/quote_detail_screen.dart | 2 | Hai cặp ngày và thời hạn đặt cạnh nhau; các ô còn lại đã có tiêu đề phân cách. |
| profile/profile_screen.dart | 5 | Phát hiện thêm 6 ô liên tiếp trong hồ sơ. |
| admin/admin_prices_screen.dart | 5 | Phát hiện thêm 6 ô liên tiếp trong form nạp giá. |

Các hộp thoại và sheet còn lại đã rà có một ô nhập, hoặc các ô được phân cách bằng nội dung hay khoảng đệm sẵn có. Form khách hàng dùng đệm dưới 16 px theo thiết kế hiện tại nên giữ nguyên.

## Ảnh trước và sau

Ảnh được dựng từ widget Flutter với khung 400 × 800 px, dùng giao diện của ứng dụng.

### Thêm khu vực

Trước

![Thêm khu vực trước](UI-form-field-spacing/khu-vuc-truoc.png)

Sau

![Thêm khu vực sau](UI-form-field-spacing/khu-vuc.png)

### Thêm vật liệu

Trước

![Thêm vật liệu trước](UI-form-field-spacing/vat-lieu-truoc.png)

Sau

![Thêm vật liệu sau](UI-form-field-spacing/vat-lieu.png)

## Lệch kế hoạch

Không.

## Câu hỏi còn mở

Không.
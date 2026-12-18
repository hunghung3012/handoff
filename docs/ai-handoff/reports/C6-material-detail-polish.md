# Báo cáo: C6-material-detail-polish

Nhánh `fix/C6-material-detail-polish` (đã push, chưa merge) · Base `d07a000`.

## Commit theo bước

- [1] `ab1d57b` feat(C6): [1] làm gọn màn chi tiết vật liệu
- [2] `c2cca84` fix(C6): [2] khóa giá khi thêm từ Sở XD

## Test

`flutter analyze` sạch. `flutter test` xanh, 123 test gồm 1 test chụp ảnh tạm thời đã gỡ sau khi chạy. Không chạy test-all theo quy trình mới dành cho thay đổi giao diện.

Đã rà các nơi mở form. Kết quả `null` khi huỷ được xử lý bởi các kiểm tra `== true` hoặc `!= null`.

## Tiêu chí xong

- [x] Màn rộng 2 cột, nội dung không quá 1080 px; điện thoại 1 cột; ảnh vuông không kéo giãn hết bề ngang.
- [x] Chi tiết có ảnh hoặc ô thêm ảnh, giá nổi bật và chip, bảng thuộc tính, thẻ lịch sử giá và dự toán.
- [ ] Thêm từ Sở XD khóa ô giá và có chú thích; thêm tay và sửa vẫn nhập được. Kiểm thử đạt, nhưng ảnh chụp cho thấy chú thích bị cắt ở hai dòng trong hộp thoại hẹp.
- [x] Flutter analyze và test xanh; có ảnh trong báo cáo. Mã chỉ thay đổi trong phạm vi đã thống nhất.

Ảnh chụp từ màn Flutter với dữ liệu thử và ảnh mẫu trong repo.

![Màn rộng không ảnh](C6-material-detail-polish-images/1400-no-photo.png)
![Màn rộng có ảnh](C6-material-detail-polish-images/1400-photo.png)
![Điện thoại không ảnh](C6-material-detail-polish-images/400-no-photo.png)
![Điện thoại có ảnh](C6-material-detail-polish-images/400-photo.png)
![Form thêm từ Sở XD](C6-material-detail-polish-images/catalog-form.png)

## Lệch kế hoạch

- [2] Lệch kế hoạch: sửa nút Huỷ trả null — lỗi kiểu dữ liệu sẵn có khi huỷ thêm từ Sở XD. Đã thống nhất với người dùng và thêm test huỷ.

## Câu hỏi còn mở

- Có cho phép tăng `helperMaxLines` khi cần để hiển thị trọn chú thích ở hộp thoại hẹp không? Kế hoạch hiện quy định 2 dòng.

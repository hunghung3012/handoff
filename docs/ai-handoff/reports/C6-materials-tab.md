# Báo cáo: C6-materials-tab

Nhánh `feature/C6-materials-tab` · Base `523015f` · Đã đẩy nhánh, chưa merge.

## Commit theo bước

- [1][2] `27d18bc` lịch sử giá, API chi tiết và thêm từ Sở XD (hai bước đã gộp theo bàn giao).
- [3] `0d40e2a` tab Vật tư trong ứng dụng chính.
- [4] `67588d5` chi tiết vật liệu và lịch sử giá.
- [5] `1e32846` thêm vật liệu và tìm cửa hàng từ màn chọn.
- [6] `8dda92c` chuyển lối vào cũ và cập nhật tài liệu.

## Test

`scripts/test-all.ps1` xanh. Estimator 109, vision 36, assistant 20 (1 deselected), gateway 146 (1 skipped), PostgreSQL 147, Flutter 116. `flutter analyze` và `pnpm typecheck` sạch.

Máy chưa có `uv` trên PATH. Khi chạy test-all, lệnh `uv run pytest` được chuyển qua Python trong `.venv` của từng service. Không sửa script hay mã nguồn để chạy test.

## Tiêu chí xong

- [x] Thợ thấy tab Vật tư với ba mục, không còn tab Cửa hàng riêng; khách giữ nguyên.
- [x] Lọc giá cũ 90 ngày và menu + Thêm đủ bốn cách.
- [x] Thêm từ Sở XD lấy giá từ server, lưu nguồn Sở XD.
- [x] Ghi lịch sử giá khi tạo hoặc đổi giá bằng tay, nhập file, thêm từ Sở XD; migration tạo mốc đầu và xóa vật liệu xóa lịch sử. Kiểm thử gateway dùng dữ liệu nhập mô phỏng.
- [x] Chi tiết có lịch sử giá và dự án đang dùng.
- [x] Màn chọn trả ngay vật liệu mới và mở được cửa hàng (kiểm thử widget).
- [x] `/dev/materials` chuyển về tab Vật tư; hồ sơ bỏ nút cũ.
- [ ] Test-all xanh và đủ ảnh báo cáo. Đã chụp tab và chi tiết bằng cách thêm tay rồi sửa giá trong môi trường thử nghiệm. Chưa chụp màn chọn vật liệu hoặc nhập T01 rồi T08 để chụp chi tiết. Luồng tạo dự án trên giao diện yêu cầu chọn khách và gửi lời mời, nên đã dừng trước khi gửi.

## Ảnh giao diện

![Tab Vật tư](C6-materials-tab-images/materials-tab.jpg)

![Chi tiết với hai mốc giá](C6-materials-tab-images/material-detail.jpg)

## Lệch kế hoạch

- [3] Chỉ vô hiệu hóa nút thêm khi `unitPrice == null`, kèm chữ “Chưa quy đổi được giá về đơn vị nhóm, không thêm được”. Theo quyết định của người dùng, `selectable == false` vẫn được thêm khi có giá vì API chỉ cần giá nguyên dương.
- [4] Bỏ nút Tìm cửa hàng tùy chọn vì chưa có cách mở ShopsScreen theo tên nhà cung cấp đã lưu một cách đơn giản.
- [5] Kiểm tra bằng widget test, chưa có ảnh màn chọn vì luồng trên yêu cầu gửi lời mời.

## Câu hỏi còn mở

- Có thể dùng một khách thử nghiệm và tạo lời mời trong môi trường thử nghiệm để chụp màn chọn vật liệu không?

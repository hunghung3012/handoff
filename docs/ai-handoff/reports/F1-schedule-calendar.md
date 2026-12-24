# Báo cáo: lịch thi công thanh màu, chụp ảnh theo việc, thợ xác nhận thay khách

Nhánh: `feature/F1-schedule-calendar` · Base: `e086611` · 24/12/2026
Bước [1]–[8] và phần lớn [9] do Codex code, Claude kiểm từng bước. Codex hết tài khoản giữa bước [9], hung giao Claude làm nốt.

## Commit theo bước
- [1] `f64dd06` · [2] `8914462` · [3] `f208fc3` · [4] `2d6bbc8` · [5] `ef6637b` · [6] `e89771d`
- [7] `4680bb0` · [8] `db9c20d` · [9] `7d622b7` · [10] `c2e6e41`
- `fdd0374`: luật số 1, Codex nhận lời hung duyệt do Claude trích nguyên văn (hung yêu cầu).

## Test
Flutter analyze sạch, 267 test · gateway typecheck sạch, 288 test (RAM), 293/293 (Postgres tạm) · estimator 207 ·
vision 31 · assistant 447 · ai-bridge 85.

## Chạy thật (bản web release, cảm ứng giả lập, estimator thật với định mức mẫu, gateway lưu RAM, kho ảnh giả)
Đi hết: báo giá có số thợ, việc chờ và ngày xong → Khách đã duyệt → lịch nháp → kéo dời, kéo mép, dời cả / chỉ việc này →
cập nhật % theo ngày → thêm phát sinh vào lịch → Đã nhận tiền → 100 % → Khách đã nhận bàn giao → màn khách chỉ xem.
Lưu một ảnh khi % không đổi: dự án vẫn ở "Đã ký", nhật ký gắn đúng việc.

![Báo giá, kéo thanh, trang ngày, biểu đồ](F1-schedule-calendar-images/chay-thu.png)

Chạy thật tìm ra 8 lỗi giao diện, đã sửa ở `c2e6e41`: hai việc sơn trùng tên, công tắc tắt nhìn như bật, chữ căn giữa, mức Tuần
dính chữ, thiếu lời nhắc chọn ngày, ô nhập sát nhau, nút dạng chữ, nhãn ảnh quá nhỏ.

## Lệch kế hoạch
- [3] Thợ không xác nhận thay được đợt của phát sinh đã có yêu cầu thanh toán G4 — tránh ghi tiền hai nơi.
- [5] Việc bắt đầu đúng ngày kết thúc cũ và còn kéo dài cũng được dời theo — việc cùng bước dùng chung phần ngày.
- [9] Luật dời việc sau có thêm bản Dart cho lịch nháp (chưa lưu nên chưa có gì để gateway tính), kiểm bằng cùng bộ ca với estimator.

## Chưa kiểm
- Chụp bằng camera trên điện thoại thật (Android, iOS).
- Ảnh trên Cloudinary thật trong luồng mới (đường tải ảnh không đổi).

## Câu hỏi còn mở
- Trình tự thi công trong `data/schedule/trade-order.json` cần người biết nghề xem lại.
- Hộp chọn ngày của Flutter đang hiện tiếng Anh ở mọi màn (có từ trước): muốn tiếng Việt cần bật `flutter_localizations`.

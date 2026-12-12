# Thuật ngữ

| Từ | Nghĩa | Tên trong code |
|---|---|---|
| Thợ | Nhà thầu/thợ hoàn thiện, người tạo dự án | `contractor` |
| Khách hàng | Chủ nhà | `client` |
| Lời mời | Lời mời khách vào dự án | `invite` |
| Dự án | Một công trình tại một địa chỉ | `project` |
| Khu vực | Một không gian cần làm trong dự án: phòng ngủ, phòng khách, bếp, WC, ban công, hành lang, cầu thang… (UI ghi "Khu vực"; đổi chữ ở `apps/mobile/lib/src/core/i18n/labels.dart` + `AREA_LABEL` trong `services/estimator/src/estimator/documents.py`) | `room`, `kind`: `bedroom` `living` `kitchen` `wc` `balcony` `corridor` `stairs` `other` |
| Bề mặt | sàn / tường / trần | `surface`: `floor` `wall` `ceiling` |
| Số đo | D×R×C của phòng sau khi thợ xác nhận | `measurement` |
| Định mức | Hao phí VL/NC/máy cho 1 đơn vị công tác (TT 12/2021/TT-BXD) | `norm` (mã `AK.51240`…) |
| BOQ | Bảng khối lượng + đơn giá | `boq` |
| Dự toán | BOQ do hệ thống tự tính | `estimate` |
| Báo giá | Bản thợ gửi khách, có version | `quote` |
| Phát sinh | Thay đổi sau khi duyệt | `change_order` |
| Đợt thanh toán | Một lần trả tiền theo mốc | `payment_milestone` |
| Giữ lại bảo hành | % giữ đến hết hạn BH | `retention` |
| Punch list | Danh sách lỗi khi nghiệm thu | `punch_item` |
| VL / NC / Máy | Vật liệu / nhân công / máy thi công | `material` `labor` `machine` |

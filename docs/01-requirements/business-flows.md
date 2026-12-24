# Mạch logic chính

Nguồn ý tưởng ghi trong ngoặc: OCE, CWICR, CAC2, App cũ, Đo phòng, Mới. Giải thích ở [../05-references/sources.md](../05-references/sources.md).

```mermaid
flowchart TD
  subgraph T[Thợ]
    T1[Thêm khách hàng<br/>tên + SĐT + email]
    T2[Tạo dự án, thêm phòng]
    T3[Chụp 2 ảnh + marker A4]
    T4[Xác nhận số đo]
    T5[Chọn vật liệu, phương án]
    T6[Lập báo giá từ dự toán]
    T7[Thi công theo hạng mục<br/>% tiến độ, phát sinh]
    T8[Sửa lỗi punch list]
  end
  subgraph H[Hệ thống]
    H1[Tạo lời mời pending]
    H2[Đo phòng MoGe-2]
    H3[Retexture + BOQ định mức]
    H4[AI kiểm tra báo giá]
    H5[Khoá báo giá, sinh HĐ + lịch thanh toán]
    H6[Mở đợt thanh toán]
    H7[Biên bản nghiệm thu]
  end
  subgraph K[Khách hàng]
    K1[Đăng nhập SĐT/email đã xác thực]
    K2{Chấp nhận lời mời?}
    K3{Duyệt báo giá?}
    K4[Trả tiền đợt]
    K5[Nghiệm thu, punch list]
    K6[Bảo hành + đánh giá thợ]
  end
  T1 --> T2 --> H1
  K1 --> K2
  H1 --> K2
  T2 --> T3 --> H2 --> T4 --> T5 --> H3 --> T6 --> H4 --> K3
  K3 -- yêu cầu sửa → version mới --> T6
  K3 -- duyệt --> H5 --> T7 --> H6 --> K4
  K4 -. còn hạng mục .-> T7
  K4 --> K5 --> T8 --> H7 --> K6
```

## Các bước

Nếu khách đồng ý ngoài ứng dụng, thợ chủ dự án có thể xác nhận thay khi duyệt báo giá, duyệt phát sinh,
ghi nhận thanh toán đợt hoặc nhận bàn giao ở các bước 8–11. Gateway lưu người thao tác, thời điểm ghi
và ngày khách đồng ý theo [ADR-0026](../04-decisions/0026-on-behalf.md). Khách vẫn phải nhận lời mời để xem dự án.

1. **Thêm khách hàng (thợ).** Tên, SĐT, email (ít nhất 1). Gateway chuẩn hoá SĐT về E.164 (+84…), email chữ thường, chặn trùng trong danh bạ của thợ. *(App cũ: module client; Mới: chuẩn hoá)*
2. **Tạo dự án (thợ).** Gắn khách, thêm phòng. Gateway tạo lời mời `pending`. *(App cũ; Mới: lời mời)*
3. **Khảo sát (thợ).** Marker A4, 2 ảnh vuông góc/phòng. Vision đo D×R×C + sai số. Thợ xác nhận/sửa. Không marker thì nhập 1 cạnh đo thước. *(Đo phòng; CAC2: người xác nhận)*
4. **Chọn vật liệu (thợ, có thể cùng khách).** Theo hạng cơ bản/khá/cao cấp, 2–3 phương án. Retexture ra ảnh phòng mới. *(CAC2; Đo phòng)*
5. **Dự toán (hệ thống).** Khối lượng → mã định mức → VL/NC/máy → đơn giá vùng → khoảng giá min/median/max → markup. *(CWICR; OCE)*
6. **Báo giá (thợ).** Từ dự toán, override có lý do, điều khoản, loại trừ, bảo hành, lịch thanh toán. AI kiểm tra. Gửi = version 1. *(App cũ: estimate → proposal; CAC2: override; Mới: AI kiểm tra)*
7. **Khách vào dự án.** Đăng nhập OTP SĐT / email đã xác thực → thấy lời mời → chấp nhận thì vào, từ chối thì báo thợ. *(OCE: cổng khách; Mới)*
8. **Duyệt báo giá.** Nếu thợ bấm Sửa bản đã gửi, khách vẫn xem được bản cũ nhưng không thể duyệt nữa. Thợ sửa trên nháp mới. Khi duyệt, hệ thống khoá snapshot, sinh HĐ PDF và lịch thanh toán. *(App cũ, OCE)*
9. **Thi công (thợ).** Thợ có thể xem thử lịch lúc lập báo giá. Sau ký, thợ chọn tạo lịch, chỉnh ngày và lưu để khách xem. Mỗi dòng báo giá có một thanh. Thợ có thể thêm việc làm, thời gian chờ hoặc phát sinh tăng đã duyệt. Dời lịch không làm đổi % hay đợt thanh toán. Có hoặc chưa có lịch, thợ vẫn cập nhật % từng dòng và ghi riêng nhật ký ngày làm, số thợ, ghi chú, ảnh chung hay ảnh theo việc (Trước / Đang làm / Xong). Khách xem được cả ảnh và nhật ký. Phát sinh thêm/bớt dòng cần duyệt. *(OCE, App cũ)*
10. **Thanh toán theo đợt.** Đạt mốc % → mở đợt → khách báo đã trả (ảnh) → thợ xác nhận. Giữ 5% bảo hành. *(OCE; App cũ: invoice)*
11. **Nghiệm thu.** Khách ghi punch list, thợ sửa, đóng từng mục → biên bản, đợt cuối. *(OCE)*
12. **Bảo hành, đánh giá.** Yêu cầu BH khi còn hạn; hết hạn trả tiền giữ lại; khách đánh giá thợ. *(OCE; Mới)*

## Quy tắc lời mời (A5–A8)

- Lời mời gắn với SĐT/email của hồ sơ khách. Khách chưa có tài khoản thì lời mời nằm chờ.
- Chỉ khớp khi SĐT đã qua OTP hoặc `email_verified = true`.
- Chấp nhận → gateway ghi `clientUid` lên dự án. Từ chối → báo thợ. Thợ thu hồi được khi còn `pending`.
- 1 tài khoản khách nhận lời mời từ nhiều thợ.

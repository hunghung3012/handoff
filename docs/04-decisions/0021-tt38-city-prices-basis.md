# ADR-0021: Định mức Thông tư 38/2026, giá theo 3 thành phố, ghi rõ nguồn từng đơn giá

- Trạng thái: Đã chốt (2026-12-24). Kế hoạch: `docs/ai-handoff/plans/C2-norms-tt38-3-cities.md`.

## Bối cảnh
App cũ chỉ có 8 việc theo Thông tư 12/2021 và giá Hà Nội. Thợ cần nhiều việc hơn và giá đúng nơi làm.

## Quyết định
- 668 việc của Thông tư 38/2026 thay bộ cũ. 8 khoá việc cũ (`tile`, `paint`…) giữ nguyên; việc khác dùng mã định mức làm `work`.
- 3 bảng giá: Đà Nẵng, Hà Nội, TP.HCM. Khu vực lấy từ địa chỉ dự án, nơi khác dùng Đà Nẵng, thợ đổi được. Dự án cũ đang để Hà Nội
  chuyển sang Đà Nẵng (hung chốt); dự toán, báo giá, hợp đồng đã lưu giữ nguyên số.
- Mỗi đơn giá có `basis`: published, borrowed (kèm tỉnh cho mượn), nearest, computed, reference, estimated, provisional.
  Giá `estimated` dùng được nhưng phải bấm "Vẫn gửi" trước khi gửi báo giá. Khách không thấy `basis` và cảnh báo nội bộ.
- Dữ liệu nạp từ `data/catalog/tt38/` và `data/catalog/published/` bằng lệnh `tt38`; thiếu 1 giá thì rollback cả lần nạp.

## Hệ quả
- Đổi giá theo kỳ mới: làm lại file dữ liệu rồi chạy lại lệnh `tt38`, hoặc nạp PDF qua màn quản trị (J1).
- 86 trong 668 việc có ít nhất 1 đơn giá ước tính, cần người có nghề xem lại.

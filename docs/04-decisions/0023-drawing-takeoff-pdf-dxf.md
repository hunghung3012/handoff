# ADR-0023: Đo phòng từ bản vẽ PDF / DXF, dùng lại code OpenConstructionERP

- Trạng thái: Đã chốt (2026-12-24, hung)

## Bối cảnh
Thợ hay có bản vẽ PDF hoặc AutoCAD. OpenConstructionERP (commit `b3cb6a9`) đã có phần đọc nét và phần "chạm một lần ra phòng".
hung cho copy thẳng code đó để khỏi viết lại.

## Quyết định
1. Chỉ nhận **PDF và DXF**. DWG: thợ lưu thành DXF. IFC và Revit ngoài phạm vi.
2. PDF và DXF đổi về **một dạng trang nét chung** (`Sheet`), nên dùng chung một engine và một màn hình.
3. Đọc file ở **vision** (Python). Engine tìm đường bao phòng ở **gateway** (TypeScript, chạy trong `worker_threads`), vì copy nguyên bản được.
   Đây là ngoại lệ hẹp của ADR-0001: engine chỉ trả đường bao gợi ý. m², chu vi, tường vẫn do **estimator** tính bằng Decimal.
4. Thợ luôn xác nhận tỉ lệ (khi chưa chắc) và số đo trước khi dùng (AGENTS.md luật 5).
5. Code copy **không vào git**: nằm ở `services/vision/vendor/oce/` và `services/gateway/vendor/oneclick/` (gitignore), do
   `scripts/setup-drawing-vendor.mjs` copy từ `tham_khao`, file gốc giữ nguyên. Code trong git gọi qua interface
   và chạy được khi thiếu vendor (chỉ mất phần chạm một lần).

## Phương án đã bỏ
- Viết lại engine bằng Python: đúng ADR-0001 hơn nhưng tốn công và mất bộ test gốc.
- Vẽ PDF trong app bằng `pdfrx`: bản mới cần Flutter 3.50, và DXF vẫn cần cách vẽ khác. Server trả PNG dùng được cho cả hai.
- Gọi phần mềm đổi DWG của DDC: phần mềm đóng, chưa thử, để sau.

## Hệ quả
- Gateway có thêm việc nặng CPU, phải ở worker và có giới hạn thời gian.
- Phòng đa giác không có dài × rộng: sơ đồ cắt gạch (D3) không chạy, dùng m² cộng hao hụt.
- Máy mới phải có thư mục `tham_khao/OpenConstructionERP` và chạy script vendor thì mới có chạm một lần.
- Bản scan chỉ đo được bằng chấm góc.

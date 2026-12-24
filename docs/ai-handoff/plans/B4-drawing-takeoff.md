# Kế hoạch: Đo phòng từ bản vẽ PDF / DXF

- Mã nghiệp vụ: B4 (thêm nguồn số đo), B5 · Nhánh: `feature/B4-drawing-takeoff` · Người review: Claude (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md).
- hung chốt 24/12/2026: chỉ PDF và DXF; đo bằng **chấm góc** và **chạm một lần**; DWG thì thợ tự lưu thành DXF;
  được copy thẳng code trong `D:\GraduationProject\DATN\tham_khao\OpenConstructionERP` (dưới đây gọi là `OCE/`), không viết lại;
  **code copy tách riêng và không push lên git** (mục 2.1).

## 1. Mục tiêu (người dùng thấy gì)

Tab Khu vực → **Bản vẽ** → tải PDF / DXF → đặt tỉ lệ → chạm vào phòng (hoặc chấm từng góc) → nhập tên, chiều cao, cửa →
**Xác nhận số đo**. Phòng dùng được ngay ở Dự toán như phòng đo bằng ảnh.

**Tham khảo GitHub:** [OpenConstructionERP](https://github.com/datadrivenconstruction/OpenConstructionERP) commit `b3cb6a9`.
Họ đọc nét PDF trong trình duyệt (PDF.js) và DXF bằng `ezdxf`, hai màn hình riêng. Handoff copy phần đọc nét PDF bản Python
(`pdf_reader.py`), phần đoán tỉ lệ và engine chạm một lần (TypeScript), nhưng đưa PDF và DXF về **một** dạng trang nét chung,
nên chỉ cần một màn hình và một engine. Không dùng gói xem PDF cho Flutter (`pdfrx` bản mới cần Flutter 3.50, máy đang 3.41):
server vẽ trang ra PNG.

**Thiết kế giao diện**

1. *Danh sách bản vẽ* (`DrawingsScreen`): thẻ mỗi file: tên, loại, số trang, trạng thái (đang đọc / sẵn sàng / lỗi + lý do).
   Nút **Tải bản vẽ** (`.pdf`, `.dxf`). Chọn `.dwg` → hộp hướng dẫn: "Mở bằng AutoCAD, chọn Save As → DXF rồi tải lại".
   Trống: `EmptyState` có nút tải. Đọc file chạy nền, tự hỏi lại 2 giây.
2. *Màn đo* (`DrawingMeasureScreen`): bản vẽ chiếm toàn màn hình, phóng to / kéo bằng 2 ngón (`InteractiveViewer`).
   - Thanh trên: tên file, chọn trang, chip tỉ lệ (`1:100`, hoặc cam "Chưa có tỉ lệ").
   - Thanh dưới: **Chạm phòng** · **Chấm góc** · **Hoàn tác** · **Lớp** (chỉ DXF).
   - Chưa có tỉ lệ → khoá 2 nút đo, bấm vào thì mở hộp tỉ lệ. Bản scan (không có nét) → khoá Chạm phòng, ghi "Bản vẽ dạng ảnh, hãy chấm góc".
   - Chạm phòng: vòng quay nhỏ tại điểm chạm → tô xanh mờ + viền, các góc kéo được. Độ chắc < 0,65: viền cam + "Kiểm tra lại đường bao".
     Không tìm ra: thanh báo lý do tiếng Việt + nút "Chấm góc".
   - Chấm góc: mỗi chạm thêm một góc, chạm lại góc đầu (hoặc nút **Xong**, từ 3 góc) để khép kín.
   - Có vùng → thẻ dưới: `Sàn 29,73 m² · Chu vi 21,81 m` (số từ server, thả tay sau khi kéo thì tính lại), nút **Bỏ**, **Dùng phòng này**.
   - Phòng đã đo từ trang này hiện viền xám + tên.
3. *Hộp tỉ lệ*: gợi ý đọc được từ bản vẽ (bấm để nhận), các mức 1:20 / 1:25 / 1:50 / 1:75 / 1:100 / 1:200 / tự nhập,
   và **Đo 2 điểm**: chạm 2 điểm rồi nhập chiều dài thật (m). DXF có đơn vị thì tỉ lệ có sẵn, DXF đoán đơn vị phải xác nhận.
4. *Phiếu phòng*: phòng mới (tên, loại) hoặc gán vào phòng có sẵn; chiều cao trần (bắt buộc); cửa đi / cửa sổ (dùng lại phần nhập cửa
   của hộp xác nhận hiện có). Nút **Xác nhận số đo**. Lỗi hiện ngay trong phiếu, giữ dữ liệu đã nhập.
5. Thẻ phòng: phòng đa giác ghi "Đã xác nhận: từ bản vẽ · cao 2,8 m" thay cho D × R × C, có nút **Xem trên bản vẽ**.
   Thêm nút **Đo từ bản vẽ** cạnh "Đo bằng ảnh", "Nhập tay".

## 2. Phạm vi

Được sửa: `services/vision`, `services/estimator` (geometry), `services/gateway` (module `drawings`, `rooms`, store, client Python),
`apps/mobile/lib/src/features/{drawings,rooms}` + DI + route, `packages/api-contracts`, docs liên quan, `.env.example`.
Không sửa: luồng đo ảnh, nhập tay, công thức tiền, assistant (trừ khi test cho thấy phòng không có dài × rộng làm hỏng), `OCE/` (chỉ đọc).
Thư viện mới được phép: `pypdfium2`, `ezdxf`, `numpy`, `pillow` (vision). Không thêm thư viện cho gateway và Flutter.

### 2.1 Code copy của OCE: chỉ ở máy, không vào git

- Hai thư mục, cả hai nằm trong `.gitignore`: `services/vision/vendor/oce/` (Python) và `services/gateway/vendor/oneclick/` (TypeScript).
- `scripts/setup-drawing-vendor.mjs` (có trong git) copy file từ `OCE/` vào hai thư mục đó và chỉ thay đường import, phần còn lại của file giữ nguyên.
  Đường dẫn OCE mặc định `../tham_khao/OpenConstructionERP`, đổi bằng `OCE_DIR`. Chạy lại bao nhiêu lần cũng được;
  script kiểm commit `b3cb6a9`, khác thì cảnh báo. Test của OCE copy cùng chỗ và cũng không vào git.
- **Không chép đoạn code nào của OCE vào file có trong git.** File trong git chỉ gọi vendor qua interface của mình (`PlanReader`, `RoomDetector`), nạp động.
- Thiếu vendor thì app vẫn chạy: PDF vẫn vẽ ra ảnh và chấm góc được, tỉ lệ thợ tự đặt; Chạm phòng trả lỗi `503` "Chưa cài phần chạm một lần (chạy scripts/setup-drawing-vendor.mjs)".
  DXF không cần vendor để đọc nét, chỉ cần cho Chạm phòng.
- Typecheck, build và test trong git phải xanh cả khi **không có** vendor (test cần vendor thì `skip` có ghi lý do).
- File PDF mẫu cũng do script copy, không vào git. Test trong git dùng PDF tự tạo.

## 3. Hiện trạng code

| File | Đang làm gì |
|---|---|
| `services/gateway/src/modules/rooms/rooms.service.ts` | số đo `photo` / `manual`, `confirm()` luôn cần dài × rộng × cao rồi gọi `geometryAreas` |
| `services/estimator/src/estimator/geometry.py` | `room_areas()` chỉ tính phòng chữ nhật |
| `services/gateway/src/store/pg/migrations.ts` | mới nhất `0032_market_searches`; `measurements.source CHECK IN ('photo','manual')` |
| `services/gateway/src/modules/estimates/estimates.service.ts` | lấy `m.areas`; `dims` (sơ đồ cắt gạch) chỉ gửi khi có dài và rộng → phòng đa giác tự rơi về m² + hao hụt |
| `services/gateway/src/modules/material-imports/import-files.ts` | mẫu tải multipart, lưu Cloudinary, xử lý nền |
| `apps/mobile/lib/src/features/rooms/presentation/rooms_tab.dart` | thẻ phòng, `_ConfirmDialog` nhập cửa |

## 4. Hợp đồng dữ liệu

**Trang nét (`Sheet`)**, dùng chung PDF và DXF. Hệ toạ độ: gốc trên trái, y xuống, đơn vị "điểm trang".
PDF: 1 điểm = 1/72 inch, đã xoay theo `/Rotate`. DXF: quy về cỡ như bản vẽ 1:100, tức `28,3465 điểm = 1 m`, vì các ngưỡng của engine tính theo cỡ này.

```
{ width, height, count, truncated,
  coords_b64,  # Float32 LE, x1 y1 x2 y2 mỗi đoạn
  flags_b64,   # Uint8: 1 nét, 2 tô, 4 đoạn của đường cong (đúng cờ của engine)
  widths_b64,  # Float32
  layer_b64,   # Uint16 chỉ số vào layers (PDF: toàn 0)
  layers: [{ name, count }] }
```

**Vision** (nội bộ, `X-Internal-Key`)
- `POST /drawings/read` `{ filename, file_b64 }` → `{ kind, pages: [{ index, sheet, is_scan, scale: { units_per_metre?, source, label?, needs_confirm, choices[] } }] }`.
  `source`: `text` | `dxf_units` | `dxf_guess` | `none`. Lỗi → `422` có lý do tiếng Việt (mật khẩu, hỏng, DWG đổi đuôi, quá nhiều nét).
- `POST /drawings/render` `{ filename, file_b64, page, hidden_layers? }` → PNG (cạnh dài 3000 px). PDF vẽ bằng pdfium, DXF vẽ từ các đoạn bằng Pillow, nền trắng.

**Estimator** `POST /geometry/areas`: mỗi phòng nhận **hoặc** `length_m, width_m` **hoặc**
`outline: { points: [[x, y]…], holes: [[[x, y]…]…], units_per_metre }` (chuỗi decimal), luôn có `height_m`. Thêm
`POST /geometry/outline` `{ outline }` → `{ floor_m2, perimeter_m }` cho màn đo xem trước khi chưa có chiều cao.
Sàn = trần = (vòng ngoài − lỗ) / tỉ lệ². Chu vi tường = chu vi vòng ngoài + chu vi các lỗ. Mọi phép tính Decimal.
Từ chối: < 3 điểm, tự cắt, diện tích 0, lỗ lớn hơn vòng ngoài.

**Gateway** (thợ của dự án; khách chỉ xem số đo như cũ)
- `POST /v1/projects/:id/drawings` (multipart) → 202 `{ id, status: 'processing' }`; `GET /v1/projects/:id/drawings`; `GET|DELETE /v1/drawings/:id`
- `GET /v1/drawings/:id/pages/:n/image?hidden=…` → PNG
- `PUT /v1/drawings/:id/pages/:n/scale` `{ ratio }` | `{ points: [[x,y],[x,y]], lengthM }` | `{ accept: true }`
- `POST /v1/drawings/:id/pages/:n/detect-room` `{ x, y, hiddenLayers? }` → `{ outer, holes, floorM2, perimeterM, confidence, notes[] }`; không ra → `422` có lý do tiếng Việt
- `POST /v1/drawings/:id/pages/:n/outline` `{ outer, holes }` → `{ floorM2, perimeterM }`
- `POST /v1/projects/:id/rooms/:roomId/measurements/drawing` `{ drawingId, page, outer, holes, heightM, openings }` → số đo
  `awaiting_confirmation`, rồi dùng `POST /v1/measurements/:id/confirm` như cũ.
- Số đo thêm `source: 'drawing'` và `outline: { drawingId, page, outer, holes, unitsPerMetre }`; **tỉ lệ lấy từ server, không nhận từ app**.
- Cấu hình: `DRAWING_MAX_BYTES` (mặc định 20 MB), tối đa 30 trang, 300.000 đoạn mỗi trang.

## 5. Các bước (mỗi bước 1 commit)

### [1] Vision: đọc PDF và DXF thành trang nét
- [1.0] `.gitignore` và `scripts/setup-drawing-vendor.mjs` theo mục 2.1 (cả phần TypeScript dùng ở bước [2]).
- [1.1] PDF. Script copy vào `vendor/oce/`: `OCE/backend/app/core/{pdf_reader,pdf_paint_scan}.py`,
  `OCE/backend/app/modules/takeoff/vector/{extract,geometry,model,spatial}.py`, `takeoff/scale_detect.py`. Viết mới `drawings/sheet.py` (đổi sang `Sheet`), `drawings/pdf.py`, route `/drawings/read`, `/drawings/render`.
  Dùng toạ độ **đã xoay** (`drawings(displayed=True)`). Loại `vendor` khỏi ruff.
- [1.2] DXF bằng `ezdxf`: `recursive_decompose` để bung block, đổi đường cong thành đoạn, bỏ chữ, kích thước, lớp tắt / đóng băng. Đơn vị theo `$INSUNITS`;
  thiếu thì đoán như `infer_units_from_extents` của OCE và `needs_confirm = true`. Lật trục y. Bỏ nét lạc rất xa cụm chính.
- File mẫu thật chỉ nằm trong vendor: `OCE/backend/app/scripts/flagship_assets/grundriss_erdgeschoss.pdf`; DXF test tạo bằng `ezdxf` ngay trong test (mm, m, không đơn vị, có block).

### [2] Gateway: engine chạm một lần
- Script copy `OCE/frontend/src/features/takeoff/lib/oneclick/{types,geom,planar,gaps,walls,arcs,hatch,analyze,engine}.ts` vào `vendor/oneclick/`
  cùng test `planGen.ts`, `corpus.ts`, `corpus.eval.test.ts`. Script chỉ thêm đuôi vào import nếu Node cần. Vendor không nằm trong `tsconfig` của gateway.
  Không copy `client.ts`, `convert.ts`, `oneclick.worker.ts`.
- Chạy trong `worker_threads` để không chặn server: hàng đợi, giới hạn 15 giây, worker chết thì tạo lại. Cache engine theo trang (tối đa 8).
  Phải chạy được cả `tsx` (dev), `vitest` và `dist` (build).
- Lý do / lỗi đổi sang tiếng Việt trong `reasons-vi.ts`.

### [3] Estimator: phòng đa giác
Theo hợp đồng mục 4. Phòng chữ nhật giữ nguyên kết quả cũ.

### [4] Gateway: module `drawings` + số đo từ bản vẽ
Migration `0033_drawings`: bảng `drawings`, `drawing_pages` (sheet lưu `bytea` nén gzip); `measurements.source` thêm `'drawing'`, cột `outline jsonb`.
File gốc lên Cloudinary (`raw`, nén gzip). Đọc file ở job nền; server khởi động lại thì file kẹt `processing` thành `failed` có lý do.
`confirm()` rẽ nhánh theo `outline`. Store file-JSON và Postgres đều phải chạy. Cập nhật OpenAPI.

### [5] Flutter
- [5.1] Repository, danh sách bản vẽ, tải file, hộp tỉ lệ. - [5.2] Màn đo: chạm phòng, chấm góc, kéo góc, lớp.
- [5.3] Phiếu phòng, thẻ phòng, "Xem trên bản vẽ".
App **không tự tính** m² hay chu vi. Đổi toạ độ màn hình ↔ trang bằng một hàm thuần có test.

### [6] Chạy thật, docs, báo cáo

## 6. Test bắt buộc
- Vision: PDF mẫu ra đúng tỉ lệ 1:100; DXF 5 × 4 m ở mm và ở m ra cùng một trang nét; DXF không đơn vị phải xác nhận; DWG đổi đuôi, PDF hỏng → 422.
- Gateway: bộ corpus của OCE qua ngưỡng gốc; **cả đường ống trên PDF mẫu: 10 phòng ra 64,09 · 18,77 · 18,89 · 23,83 · 33,60 · 29,73 · 29,67 · 36,34 · 21,95 · 31,49 m²**
  (sai ≤ 1 %); thợ khác không đọc được bản vẽ; khách không gọi được API đo; chưa có tỉ lệ → 409.
- Estimator: chữ nhật bằng đa giác tương đương, phòng chữ L, có cột giữa phòng, tự cắt → lỗi.
- Flutter: đổi toạ độ, khoá nút khi chưa có tỉ lệ, chấm góc tới khi khép kín, phiếu thiếu chiều cao.

## 7. Docs
ADR-0023, `docs/03-services/{vision,gateway,estimator,mobile}.md`, `business-table.md` (B4), `state-machines.md` nếu đổi, `docs/05-references/sources.md`
(đường dẫn mới `tham_khao/OpenConstructionERP`), `docs/setup/local-environment.md` (cách chạy script vendor).

## 8. Tiêu chí xong
- [ ] Tải PDF mẫu trong app thật, chạm 10 phòng, số khớp bản vẽ, xác nhận, lập được dự toán từ phòng đó.
- [ ] Tải một DXF, chạm phòng và chấm góc đều ra số đúng.
- [ ] `scripts/test-all.ps1` xanh, cả khi có và không có vendor.
- [ ] `git ls-files` không có file nào trong `vendor/`, không file nào trong git chép code OCE.

## 9. Ngoài phạm vi
IFC, Revit, tự đổi DWG, OCR bản scan, AI đọc bản vẽ, đếm ký hiệu cửa, trừ cửa tự động từ bản vẽ.

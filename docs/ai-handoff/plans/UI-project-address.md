# Kế hoạch: Hiện địa chỉ chữ thay vì toạ độ ở dự án

- Mã nghiệp vụ: B1 · Nhánh: `fix/B1-project-address-text` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md). Làm **sau** `UI-project-tabs-align` (cùng màn chi tiết dự án).

## 1. Mục tiêu (người dùng thấy gì)
Thẻ dự án (danh sách) và đầu màn chi tiết dự án hiện **địa chỉ chữ** kiểu
"Lưu Quang Vũ, Hoà Quý, 50500, Ngũ Hành Sơn, Đà Nẵng, Việt Nam", không còn "21.028500, 105.854200".
1. Dự án đã lưu toạ độ làm địa chỉ: sửa dữ liệu 1 lần bằng script (dò lại địa chỉ từ toạ độ đã lưu).
2. Từ nay không lưu toạ độ vào ô địa chỉ nữa.

## 2. Phạm vi
Được sửa / thêm: `apps/mobile/lib/src/core/maps/location_picker_dialog.dart`,
`apps/mobile/lib/src/features/projects/presentation/widgets/new_project_sheet.dart` (chỉ nếu cần cho bước [1]),
`services/gateway/scripts/fix-coord-addresses.ts` (mới) + 1 dòng `"fix:addresses"` trong `services/gateway/package.json`,
test Flutter `apps/mobile/test/maps_test.dart`, docs ở mục 6.
Không được sửa: API, schema DB, module geo của gateway, các màn khác.

## 3. Hiện trạng code
| File | Đang làm gì |
|---|---|
| `core/maps/location_picker_dialog.dart` dòng ~141 | `Place get _result => _place ?? Place(point: _pin, addressText: _pin.format(), ...)`: chưa dò được địa chỉ (đang dò / lỗi / chưa chạm) mà bấm OK thì **trả toạ độ dạng chữ làm địa chỉ** → form dự án điền vào ô "Địa chỉ công trình" → lưu vào `project.address`. Đây là nguồn các dự án hiện toạ độ. |
| `features/projects/presentation/widgets/new_project_sheet.dart` `_pickPlace` | `_address.text = p.addressText`. Ô địa chỉ bắt buộc khi tạo. |
| `features/projects/presentation/widgets/project_card.dart` dòng ~100, `project_detail_screen.dart` dòng ~378, `overview_tab.dart` dòng ~163 | Hiện `project.address` (không sửa, dữ liệu đúng là hiện đúng). |
| `services/gateway/src/geo/*` | `createGeoProvider(config)` → `.reverse({lat, lng})` trả `{ addressText, ... } \| null` (Mapbox, đã chạy tốt). |
| `services/gateway/scripts/seed-demo.ts` | Mẫu script dùng store + config (`loadConfig`, `createPgStore` / memory). |
| Dữ liệu | `projects.address` (chữ) + `projects.location` jsonb `{lat, lng, addressText, ...}`. |

## 4. Các bước (mỗi bước 1 commit)

### [1] Màn chọn vị trí không trả toạ độ làm địa chỉ
- `_result`: chưa có `_place` (chưa dò ra) → **không cho OK**: nút OK tắt, chữ nút "Đang tìm địa chỉ…" khi đang dò;
  dò lỗi / không thấy → hiện ô `TextField` "Nhập địa chỉ" ngay dưới dòng trạng thái, gõ ≥ 5 ký tự thì OK bật và trả
  `Place(point: _pin, addressText: <chữ đã gõ>, source: _source)`. Toạ độ vẫn trả trong `point` như cũ.
- Bỏ comment "OK luôn trả được địa điểm: … dùng toạ độ làm chữ", thay bằng doc comment `/// B1 [1]: …`.
- Test (`maps_test.dart`): geo giả trả lỗi → OK tắt; gõ địa chỉ → OK trả đúng chữ gõ; geo giả trả địa chỉ → OK trả
  địa chỉ đó; không trường hợp nào trả chữ dạng `số, số`.

### [2] Script sửa dữ liệu cũ
- `services/gateway/scripts/fix-coord-addresses.ts`, chạy `pnpm fix:addresses` (thêm script vào package.json như các
  script khác, `tsx --env-file-if-exists=.env`). Mặc định **chỉ in** (dry run), thêm `--apply` mới ghi.
- Duyệt mọi dự án (store theo `STORAGE_MODE` như app): `address` khớp `^-?\d+(\.\d+)?,\s*-?\d+(\.\d+)?$` và có
  `location` → `geo.reverse(location)` → có `addressText` thì cập nhật `address` và `location.addressText`; không có thì
  in "không dò được" và bỏ qua. In bảng: tên dự án · cũ · mới.
- Không cần test tự động (script chạy 1 lần); ghi kết quả chạy dry run trong báo cáo.

### [3] Docs
`docs/03-services/mobile.md` (mục Bản đồ: OK chỉ khi có địa chỉ chữ), `docs/setup/local-environment.md` (1 dòng lệnh
`pnpm fix:addresses [--apply]`).

## 5. Test bắt buộc
Bước [1]; `flutter analyze`, `scripts/test-all.ps1` xanh. Chạy `pnpm fix:addresses` (dry run) trên máy, chép kết quả vào báo cáo.
**Không** tự chạy `--apply`: để hung chạy sau khi xem dry run.

## 7. Tiêu chí xong
- [ ] Màn chọn vị trí không bao giờ trả toạ độ làm địa chỉ.
- [ ] Script dry run liệt kê đúng các dự án đang hiện toạ độ + địa chỉ mới dò được.
- [ ] test-all xanh.

## 8. Ngoài phạm vi
Hiện địa chỉ khách thay địa chỉ công trình; đổi giao diện chip; các màn chọn vị trí khác (khách, hồ sơ) tự hưởng bước [1].

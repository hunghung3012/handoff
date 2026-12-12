# ADR-0008: Bản đồ chọn địa chỉ dự án — flutter_map + Mapbox, OSM chỉ để dev

- Trạng thái: Đã chốt (2026-12-12)

## Bối cảnh
Thợ cần ghim đúng vị trí công trình (địa chỉ VN hay mơ hồ: ngõ, ngách, xã mới sáp nhập). Cần: bản đồ, ghim kéo được,
lấy vị trí GPS, dò ngược toạ độ → địa chỉ, tìm địa chỉ → toạ độ. Không khoá cứng vào 1 nhà cung cấp.

## Quyết định
- App: `flutter_map` (chạy web + mobile) + `geolocator`. Ghim đỏ cố định giữa màn hình, kéo bản đồ để chỉnh.
- Ảnh nền (tile) qua lớp `MapTiles` (`apps/mobile/lib/src/features/map/map_tiles.dart`):
  `MapboxTiles` khi có token công khai `--dart-define MAPBOX_PUBLIC_TOKEN=pk...`, không có thì `OsmTiles`.
- Dò địa chỉ (geocoding) **qua gateway** bằng interface `Geocoder` (`services/gateway/src/geo/geocoder.ts`):
  `MapboxGeocoder` khi có `MAPBOX_TOKEN` ở server (token bí mật không vào app), không có thì `NominatimGeocoder`
  — chỉ dev, theo chính sách Nominatim: User-Agent riêng, ≤ 1 request/giây (xếp hàng), có cache.
- Dự án lưu `address` (chữ) + `lat`, `lng`, `placeSource` (`map` | `gps` | `search`), migration `0005_project_location`.

## Hệ quả
- Production phải có token Mapbox (Nominatim/tile.openstreetmap.org không dùng cho production).
- Mạng của máy dev hiện **chặn DNS openstreetmap.org** (máy phân giải được qua 8.8.8.8 nhưng DNS mặc định thì không),
  nên fallback OSM không chạy ở đó: cần token Mapbox để thử bản đồ.

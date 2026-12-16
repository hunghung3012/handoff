# ADR-0008: Bản đồ dùng chung — flutter_map + Mapbox, OSM chỉ để dev, kiểu địa điểm `place`

- Trạng thái: Đã chốt (2026-12-12), cập nhật 2026-12-12 (tách module dùng chung, kiểu `place`)

## Bối cảnh
Thợ cần ghim đúng vị trí công trình (địa chỉ VN hay mơ hồ: ngõ, ngách, xã mới sáp nhập). Cần: bản đồ, ghim kéo được,
lấy vị trí GPS, dò ngược toạ độ → địa chỉ, tìm địa chỉ → toạ độ. Sau này nhiều tính năng khác cũng cần vị trí
(văn phòng thợ, kho vật liệu, chỉ đường, khoảng cách), nên phải là **một module dùng chung**, không khoá cứng vào
1 nhà cung cấp, không mỗi màn hình tự gọi thư viện bản đồ.

## Quyết định
**Dữ liệu** — kiểu địa điểm chuẩn hoá `Place = {lat, lng, addressText, placeId?, provider?, source}`,
`source ∈ map | gps | search | manual`:
- Postgres: `CREATE DOMAIN <schema>.place AS jsonb CHECK (...)` (migration `0007_place`). Bảng cần vị trí thêm cột
  kiểu `place` (`projects.location`, `contractors.office_location`). 0007 chuyển `projects.lat/lng/place_source` cũ sang
  `projects.location` rồi bỏ các cột đó.
- Gateway: `src/geo/place.ts` (`Place`, `PlaceInput` Zod, `toPlace`). App: `core/maps/geo_point.dart` (`Place`).
- `addressText` là địa chỉ lúc chọn (không tự cập nhật); `placeId` để tra lại nhà cung cấp khi cần.

**Gateway** — `GeoProvider` (`src/geo/provider.ts`): `reverse`, `search` (sau này thêm `route`/`distance` ở đây).
- `MapboxProvider` (Geocoding v6) khi có `MAPBOX_TOKEN`; không có thì `NominatimProvider` — chỉ dev, theo chính sách
  Nominatim: User-Agent riêng, ≤ 1 request/giây (xếp hàng).
- Luôn bọc `createCachedProvider` (TTL `GEO_CACHE_TTL_S`, tối đa `GEO_CACHE_MAX` mục; lỗi không cache).
- Giới hạn quốc gia `GEO_COUNTRY=vn`, ngôn ngữ `GEO_LANGUAGE=vi`, ưu tiên gần vị trí đang xem (`proximity`).
- Route `/v1/geo/reverse`, `/v1/geo/search` (thợ và khách), giới hạn `GEO_RATE_PER_MIN` lần/phút/người → 429 `RATE_LIMITED`.
  Token Mapbox của server không ra app.

**App** — `lib/src/core/maps/` (xem docs/03-services/mobile.md#bản-đồ): `MapConfig` (đọc `MAPBOX_PUBLIC_TOKEN`,
`MAPBOX_STYLE` từ --dart-define), `AppMap` (ảnh nền, ghim, chạm, controller, ghi nguồn), `pickLocation` (ghim đỏ là
marker gắn toạ độ: chạm / kéo ghim / tìm / GPS để đổi; phóng / kéo bản đồ không đổi điểm), `PlacePreview` (bản đồ nhỏ + chỉ đường Google Maps qua Maps URLs, không cần API key),
`LocationService` (geolocator + quyền), `GeocodingRepository` (gọi gateway).

**Ghi nguồn**: Mapbox: chữ "mapbox" góc trái + "© Mapbox © OpenStreetMap Improve this map" (có link); OSM:
"© OpenStreetMap contributors".

## Hệ quả
- Production phải có token Mapbox (Nominatim / tile.openstreetmap.org không dùng cho production). Token công khai
  `pk.*` nên giới hạn URL (account.mapbox.com → Tokens → URL restrictions: `http://localhost:*` + domain thật).
- Trước khi phát hành: thay chữ "mapbox" bằng logo chính thức (asset SVG của Mapbox) theo hướng dẫn thương hiệu.
- Mạng của máy dev hiện **chặn DNS openstreetmap.org**, nên fallback OSM không chạy ở đó: dùng token Mapbox.
- Kiểu `place` là jsonb: truy vấn không gian (gần nhất, trong bán kính) về sau cần index biểu thức hoặc chuyển sang
  PostGIS `geography` — sẽ có ADR riêng khi có tính năng cần.
- 16/12/2026: thẻ `PlacePreview` tắt bản đồ mặc định (`MAP_PREVIEW`), chỉ màn chọn vị trí có bản đồ, vì ảnh nền
  Mapbox từ mạng máy dev mất 2,5–9 s mỗi ô (docs/03-services/mobile.md#bản-đồ).
- Cache và giới hạn tần suất ở RAM: đủ cho 1 instance; nhiều instance thì thay bằng Redis (cùng interface).

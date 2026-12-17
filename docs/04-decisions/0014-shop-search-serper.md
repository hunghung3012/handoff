# ADR-0014: Tìm cửa hàng vật tư gần nhất qua Serper (Google Maps), gateway tự tính khoảng cách

- Trạng thái: Đã chốt (2026-12-18). Tab "Cửa hàng" của thợ (C7).

## Bối cảnh
Thợ cần biết quanh mình (hoặc quanh công trình) có cửa hàng vật liệu nào, cách bao xa, được đánh giá ra sao, gọi / chỉ
đường được ngay. Mapbox (ADR-0008) chỉ có geocoding địa chỉ, không có danh bạ cửa hàng VN đủ dày kèm số sao.
Google Places API cần bật thanh toán Google Cloud. Serper (serper.dev) trả kết quả Google Maps qua 1 API đơn giản
(`POST https://google.serper.dev/maps`, key ở header `X-API-KEY`): tên, địa chỉ, toạ độ, số sao + lượt đánh giá của
Google, SĐT, giờ mở cửa, `cid` / `placeId`. Gói miễn phí ~2.500 lượt, mỗi câu tìm = 1 lượt.

## Quyết định
- **Serper ở gateway** (`src/shops/serper.ts`, interface `ShopSearchProvider`): key `SERPER_API_KEY` chỉ ở server
  (luật 6), app gọi `GET /v1/shops/search` (luật 3). Đổi nhà cung cấp (Google Places, Goong…) = thêm 1 bản cài.
- **Từ khoá mặc định trong file** `data/shop-search/keywords.json` (`{ version, keywords: [{ id, label, query, default }] }`),
  gateway đọc mỗi lần gọi: sửa file là đổi danh sách, không sửa code. App chỉ tick sẵn 3 từ phổ biến (`default: true`:
  vật liệu xây dựng, gạch ốp lát, sơn; hung chốt 18/12/2026, đỡ tốn lượt), thợ tick thêm / bỏ tick / gõ thêm (≤ 5 từ). Mỗi câu tìm 1 lần Serper, chạy song song; trùng câu (khác hoa thường / khoảng trắng) gộp lại.
- **Gateway tự tính khoảng cách** (haversine, đường chim bay) từ đúng tâm thợ chọn tới từng cửa hàng và **sắp gần → xa**:
  Google xếp theo độ liên quan / độ nổi tiếng, không theo khoảng cách. Gộp trùng giữa các từ khoá theo `placeId`
  (không có thì `cid`, rồi tên + địa chỉ), ghi lại từ khoá nào ra cửa hàng đó. Chỉ giữ tiệm trong **bán kính 15 km**
  (`SHOP_SEARCH_RADIUS_KM`) và tối đa **100 tiệm gần nhất** (`SHOP_SEARCH_MAX_RESULTS`), trả `truncated` = số tiệm bị cắt.
- **Cache 24 giờ** (`SHOP_SEARCH_CACHE_TTL_S`) theo câu tìm chuẩn hoá + tâm làm tròn 2 chữ số thập phân (ô ~1,1 km):
  GPS nhích vài mét, bấm lại trong khu vực vẫn trúng cache, không tốn lượt. Lỗi không cache. Giới hạn
  `SHOP_SEARCH_RATE_PER_MIN` lần tìm / phút / người dùng.
- 1 từ khoá lỗi không làm hỏng cả lần tìm: trả kết quả các từ khoá còn lại + `failed[]`. Tất cả lỗi → báo lỗi.
- **App**: tâm mặc định là GPS máy; không có GPS (từ chối quyền, máy bàn) → dự án đầu tiên có toạ độ, không thì tâm
  mặc định Hà Nội, kèm ghi chú vì sao; đổi được sang dự án khác hoặc chọn trên bản đồ (`pickLocation`).
  "Đánh giá cao": tiệm có ≥ 5 lượt đánh giá lên trước, rồi sao, rồi số lượt (tránh tiệm 1 lượt 5★ đứng đầu).
  Chỉ đường: `https://www.google.com/maps?cid=<cid>`, không có `cid` thì chỉ đường tới toạ độ.
- **Nối với vật liệu** (hung chốt 18/12/2026): thẻ cửa hàng có "Nhập vật liệu" mở `MaterialFormDialog` điền sẵn
  Nhà cung cấp = tên tiệm, Ghi chú = SĐT + địa chỉ, Nhóm theo `category` của từ khoá tìm ra tiệm (file từ khoá).
- **Đại lý đã lưu**: bảng `saved_shops` (migration 0023), mỗi thợ 1 dòng / cửa hàng (`UNIQUE (contractor_id, place_key)`),
  lưu **bản chụp** (tên, địa chỉ, toạ độ, SĐT, cid, sao lúc lưu) + ghi chú riêng. Mở lại, gọi, chỉ đường không gọi Serper.
  Lưu lại cùng tiệm = cập nhật bản chụp, giữ id + ghi chú. Vật liệu vẫn lưu nhà cung cấp là chữ (`supplier`), không khoá
  ngoại tới `saved_shops`: bỏ lưu tiệm không làm hỏng vật liệu cũ; ô Nhà cung cấp có nút chọn từ đại lý đã lưu để
  đúng tên, không gõ sai.
- **Giờ mở cửa chuẩn hoá ở gateway** (`src/shops/hours.ts`): Serper trả object "Thứ Hai" → "07:00–17:30" lộn thứ tự,
  có thể tiếng Anh. Gateway trả thêm `openNow` (theo giờ VN UTC+7, hiểu "Mở cửa cả ngày", "Đóng cửa", nhiều ca trong ngày,
  ca qua nửa đêm), `todayHours`, `weeklyHours` (đúng 7 dòng Thứ 2 → Chủ nhật, `isToday`). Tính lúc trả về, không cache.
  App chỉ vẽ: chấm xanh / đỏ, bấm cả dòng xổ lịch tuần, hôm nay tô đậm. Đại lý đã lưu giữ cả giờ (migration 0024).

## Hệ quả
- Số sao là của Google Maps, cửa hàng nhỏ thường chỉ 1–4 lượt: chỉ để tham khảo, app ghi rõ số lượt.
- Mỗi lần tìm tốn 1 lượt Serper cho mỗi từ khoá đang tick (mặc định 3) ở khu vực mới, các lần sau trong 24 giờ miễn phí.
  Cache nằm trong RAM 1 instance gateway: khởi động lại là mất.
- Khoảng cách là đường chim bay, không phải quãng đường đi.
- Phụ thuộc dịch vụ bên thứ ba lấy dữ liệu Google: Serper đổi định dạng / ngừng → chỉ sửa `serper.ts`.

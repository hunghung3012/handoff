# ADR-0022: Giá thị trường qua Serper Shopping, mỗi lần tìm là giá mới

- Trạng thái: Đã chốt (2026-12-24). Yêu cầu: `docs/01-requirements/features/c8-market-prices.md`.

## Bối cảnh
Thợ muốn xem giá trên mạng để tham khảo khi mua. Nguồn chỉ trả tên món và một con số: không nói giá một tấm hay một m², không có
link trang bán, không cho biết tiệm ở tỉnh nào.

## Quyết định
- `POST /v1/market/search` gọi Serper `/shopping` đúng 1 lần (40 kết quả, 2 lượt), **không cache**. Interface `MarketPriceProvider`
  riêng, không dùng chung `ShopSearchProvider` (có cache 24 giờ, ADR-0014). Chỉ tìm khi thợ bấm Tìm; lọc và sắp xếp chạy trong app.
- Đơn vị, quy cách, giá m² và khoảng giá tính ở estimator `/market/analyze` bằng quy tắc, không dùng AI. **Không đoán**: đọc không ra
  thì xếp cuối danh sách và không vào khoảng giá.
- Gạch, sàn, đá có cỡ nhưng tên không ghi giá theo viên hay m² cũng coi là chưa rõ: phần lớn shop ghi giá m², chia cho diện tích
  viên sẽ ra số sai gần 3 lần (gạch 60x60 giá 200.000 đ thành 556.000 đ/m²). Cách này đã báo hung ngày 24/12/2026, chờ hung xác nhận.
- Khoảng giá: nhóm cùng đơn vị, cùng quy cách (không xét độ dày) có nhiều nơi bán nhất; mỗi nơi 1 giá; bỏ giá ≤ 1.000 đ và giá lệch
  quá 4 lần trung vị; dưới 3 nơi bán thì ẩn.
- Giá không có đường vào dự toán. Thợ phải bấm Lưu, kiểm form rồi mới thành vật liệu Của tôi (`via = market`). Form nhận giá theo
  từng đơn vị nên đổi nhóm không biến giá 1 tấm thành giá 1 m².
- Bảng `market_searches` chỉ lưu từ khoá và lúc tìm, tối đa 10 dòng mỗi thợ.

## Hệ quả
- Mỗi lần tìm tốn 2 lượt, dùng chung hạn mức với Cửa hàng. Giới hạn `MARKET_SEARCH_RATE_PER_MIN`.
- Nút Nơi bán mới là giao diện. Đổi nguồn giá: thêm 1 bản cài `MarketPriceProvider`.
- Từ khoá nhóm phổ biến, danh sách sàn, nhóm vật liệu gợi ý nằm ở `data/market-search/config.json`, sửa là có hiệu lực.

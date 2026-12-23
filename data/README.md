# data/

| Thư mục | Nội dung | Ai đọc |
|---|---|---|
| `norms/` | Định mức: mã công tác → tài nguyên × hệ số, cho 1 đơn vị | estimator |
| `prices/` | Đơn giá tài nguyên theo khu vực + kỳ, có nguồn | estimator |
| `catalog/tt38/` | 668 việc Thông tư 38/2026, giá 3 thành phố và tổng để đối chiếu với file Excel (`expected-totals.json`). Nạp bằng `python -m estimator.catalog_import.run tt38` | estimator |
| `catalog/published/` | Công bố giá Sở XD Đà Nẵng, TP.HCM tháng 11/2026, nguyên văn từng dòng | estimator |
| `shop-search/keywords.json` | Từ khoá mặc định tìm cửa hàng vật tư (C7): `id`, nhãn hiện trên app, câu tìm Google Maps, `default` = app tick sẵn, `category` = nhóm vật liệu gợi ý khi nhập vật liệu từ tiệm | gateway |
| `market-search/config.json` | Mục Thị trường (C8): nhóm phổ biến + từ khoá đã thử, cách nhận sàn TMĐT theo tên nơi bán, nhóm vật liệu gợi ý khi lưu | gateway |
| `samples/material-import/` | File mẫu thử Import vật liệu (C6) | người thử tay, test estimator |

**Cảnh báo:** số liệu hiện tại là **mẫu** để chạy thử (`"verified": false`). Trước khi dùng thật:
đối chiếu định mức với văn bản BXD gốc, giá với công bố giá Sở XD / bảng giá hãng, rồi đổi `verified` thành `true` và ghi `source`.

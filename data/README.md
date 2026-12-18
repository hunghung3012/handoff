# data/

| Thư mục | Nội dung | Ai đọc |
|---|---|---|
| `norms/` | Định mức: mã công tác → tài nguyên × hệ số, cho 1 đơn vị | estimator |
| `prices/` | Đơn giá tài nguyên theo khu vực + kỳ, có nguồn | estimator |
| `shop-search/keywords.json` | Từ khoá mặc định tìm cửa hàng vật tư (C7): `id`, nhãn hiện trên app, câu tìm Google Maps, `default` = app tick sẵn, `category` = nhóm vật liệu gợi ý khi nhập vật liệu từ tiệm | gateway |
| `samples/material-import/` | File mẫu thử Import vật liệu (C6) | người thử tay, test estimator |

**Cảnh báo:** số liệu hiện tại là **mẫu** để chạy thử (`"verified": false`). Trước khi dùng thật:
đối chiếu định mức với văn bản BXD gốc, giá với công bố giá Sở XD / bảng giá hãng, rồi đổi `verified` thành `true` và ghi `source`.

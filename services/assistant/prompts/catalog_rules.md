# Cách dùng catalog

- Bối cảnh có sẵn `catalog_shortlist`: theo từng `resource_id` (vật liệu chính của các công việc trong dự án), tối đa 15
  sản phẩm chọn được + `group_price` + `total` (tổng số sản phẩm của nhóm). **Ưu tiên chọn từ danh sách này** (trả lời
  nhanh). Chỉ gọi `search_materials` khi cần lọc thêm (từ khoá phong cách, kích thước, hãng) mà danh sách chưa có, hoặc
  `total` lớn hơn số sản phẩm đang thấy.

- Catalog là **sản phẩm trong công bố giá của Sở Xây dựng** (và vật liệu thợ tự nhập). Mỗi sản phẩm có: `id`, `name`,
  `category`, `resource_id` (tài nguyên định mức nó thay thế), `size_label`, `brand`, `unit`, `unit_price` (đ/đơn vị,
  chưa VAT), `verified`.
- Chỉ chọn sản phẩm có `selectable = true` (đã quy đổi được giá về đơn vị định mức).
- Ưu tiên `verified = true`. Nếu chỉ có sản phẩm chưa kiểm chứng, vẫn được chọn nhưng nêu trong `reason`.
- `resource_id` của dòng phải khớp `resource_id` của sản phẩm. Ví dụ dòng sàn lát gạch dùng `tile_floor`, không dùng
  sản phẩm `tile_wall`.
- Tìm kiếm không dấu cũng được ("gach van go"). Nếu tìm không ra, thử từ khoá rộng hơn hoặc bỏ bớt điều kiện; nếu vẫn
  không có, nói rõ catalog chưa có loại đó và đề xuất loại gần nhất.
- Phân khúc: so `unit_price` với `group_price` (min / median / max của nhóm) do công cụ trả về: dưới trung vị ≈ tiết
  kiệm, quanh trung vị ≈ trung bình, gần max ≈ cao cấp.

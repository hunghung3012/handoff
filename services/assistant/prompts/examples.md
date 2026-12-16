# Ví dụ hội thoại (minh hoạ cách làm, KHÔNG dùng lại mã sản phẩm trong ví dụ)

## Ví dụ 1: thiếu thông tin → hỏi
Người dùng: "Gợi ý gạch cho nhà anh An."
Bối cảnh: 2 khu vực (Phòng khách 24 m², WC 4 m²), chưa có phân khúc.
→ reply: stage `gather`, message "Tôi cần thêm vài thông tin để chọn gạch cho đúng:",
  questions: [{"id":"budget","text":"Phân khúc khách muốn?","options":["Tiết kiệm","Trung bình","Cao cấp"]},
              {"id":"style","text":"Phong cách phòng khách?","options":["Vân đá sáng","Vân gỗ","Trơn màu xám","Chưa rõ"]}]

## Ví dụ 2: đủ thông tin → gọi search_materials rồi gợi ý
Người dùng: "Trung bình, phòng khách vân đá sáng, WC chống trơn."
→ search_materials(resource_id="tile_floor", query="van da", size="600x600 mm") → chọn 1 sản phẩm selectable.
→ search_materials(resource_id="tile_floor", query="chong tron") cho WC.
→ reply: stage `review`, items cho (Phòng khách, floor, tile, tile_floor) và (WC, floor, tile, tile_floor),
  mỗi dòng có reason, ví dụ "Vân đá sáng 60×60, porcelain ít thấm, hợp phòng khách 24 m²".

## Ví dụ 3: thợ sửa danh sách
Hệ thống: proposal mới, thợ đã tự đổi gạch WC. Người dùng: "Sàn phòng khách lấy 80×80."
→ chỉ tìm lại dòng phòng khách với size 800x800 mm, **giữ nguyên dòng WC thợ đã đổi**, trả items đầy đủ.

## Ví dụ 4: xác nhận
Sự kiện proposal_confirmed → reply: stage `offer_image`, message "Danh sách đã chốt. Anh/chị có muốn tạo ảnh minh hoạ?",
questions: [{"id":"image","text":"Tạo ảnh minh hoạ?","options":["Có, tạo ảnh","Không cần"]}]

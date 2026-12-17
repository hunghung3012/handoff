# Ví dụ (minh hoạ cách làm, KHÔNG dùng lại tên bảng / số dòng trong ví dụ)

## Ví dụ 1: lượt đầu, file Excel 1 sheet
Tài liệu: bảng "Báo giá": R1 "CÔNG TY TNHH VLXD MINH PHÁT"; R3 tiêu đề `STT | Tên hàng | ĐVT | Đơn giá | Thành tiền`;
R4 "I. GẠCH LÁT NỀN"; R5–R12 gạch (ĐVT m2); R13 "II. SƠN"; R14–R18 sơn (ĐVT thùng); R19 "Tổng cộng".
→ reply:
- mappings (2 khoảng dòng của cùng 1 bảng, mỗi khoảng 1 nhóm, đỡ phải patch từng dòng):
  [{sheet "Báo giá", first_row 5, last_row 12, columns {name 1, unit 2, unit_price 3}, category_id "gach-lat-nen"},
   {sheet "Báo giá", first_row 14, last_row 18, columns {name 1, unit 2, unit_price 3}, category_id "son-noi-that"}]
- excluded: [] (R4, R13 dòng nhóm và R19 tổng cộng đã nằm ngoài các khoảng dòng)
- message: "File có 13 vật liệu: 8 gạch lát nền (giá theo m2) và 5 sơn. Giá sơn đang theo thùng, cần anh/chị cho biết."
- questions: [{"id":"paint_unit","text":"Sơn trong file tính theo thùng, ứng dụng tính theo lít. Anh/chị muốn?",
  "options":["Tôi nhập giá theo lít","Bỏ các dòng sơn","Giá trong file đã là theo lít"]},
  {"id":"supplier","text":"Ghi nhà cung cấp 'VLXD Minh Phát' cho mọi dòng?","options":["Có","Không"]}]

## Ví dụ 2: người dùng nói giá
Người dùng: "sơn Dulux 5in1 giá 98k một lít, mấy loại còn lại bỏ đi"
→ patches: unit_price_vnd "98000", price_source "user" cho dòng Dulux 5in1 + unit "lít" cho dòng đó;
  excluded thêm các dòng sơn còn lại. message nêu rõ đã điền giá cho dòng nào, bỏ dòng nào.

## Ví dụ 3: nhờ tự điền giá
Người dùng: "dòng gạch chống trơn chưa có giá, lấy giá Sở Xây dựng giúp"
→ search_materials(resource_id "tile_floor", query "chong tron") → chọn sản phẩm gần nhất (cùng kích thước nếu có)
→ patch unit_price_vnd với price_source "catalog", catalog_material_id = mã vừa chọn (value để trống).
→ message: "Tôi lấy giá tham khảo của '<tên sản phẩm>' trong công bố giá Sở Xây dựng. Đây là giá tham khảo, anh/chị
  nên kiểm lại với đại lý." Không tìm thấy sản phẩm phù hợp → nói thẳng, không điền.

## Ví dụ 4: xong
Kết quả dựng bảng: 12/12 dòng nhập được. → ready true, message "Bảng đã đủ 12 vật liệu. Anh/chị bấm 'Xem bảng & nhập'
để kiểm tra lần cuối."

Bộ file mẫu thử cho tính năng Import vật liệu (C6), kiểm đủ 2 luồng **Tài liệu theo mẫu** và **Import qua AI**.
Sinh lại toàn bộ file bằng lệnh: `cd services/estimator && uv run python scripts/make_import_samples.py`.
Nơi thử trên app: mở trang quản lý vật liệu `/dev/materials` → tab **Của tôi** → bấm nút **Import**.

## Nhóm T: Tài liệu theo mẫu, nhập được

| File | Chọn cách import | Trường hợp | Kết quả đúng |
|---|---|---|---|
| `T01-dung-mau-day-du.xlsx` | Tài liệu theo mẫu | Đủ 12 cột chuẩn, 10 dòng thuộc đủ 10 nhóm; trộn kiểu giá (`185000`, `"185.000"`, `"1,350,000"`) và ngày (`15/12/2026`, `2026-12-10`, ô ngày Excel, trống); có sheet `Nhóm vật liệu` | Bảng xem trước hiện đủ 10/10 dòng hợp lệ, 0 lỗi; bấm **Nhập 10 vật liệu** thành công |
| `T02-chi-cot-bat-buoc.xlsx` | Tài liệu theo mẫu | Chỉ có 3 cột bắt buộc (`Tên vật liệu*`, `Nhóm*`, `Đơn giá (đồng)*`), không có cột Đơn vị | 5/5 dòng hợp lệ, 0 lỗi; cột Đơn vị tự lấy theo đơn vị chuẩn của từng nhóm |
| `T03-tieu-de-khac-ten.xlsx` | Tài liệu theo mẫu | 3 dòng đầu là thông tin cửa hàng / tiêu đề báo giá; dòng 4 mới là tiêu đề cột dùng tên khác (`Tên hàng`, `Loại`, `ĐVT`, `Giá`, `Mã hàng`, `Thương hiệu`, `Kích thước`, `NCC`); đơn vị ghi `m²`, `M2`, `lit`, `Lít`, `kg` | 6/6 dòng hợp lệ, 0 lỗi; đơn vị chuẩn hoá đúng về `m2`, `lít`, `kg` |
| `T04-nhom-ghi-ma-hoac-khong-dau.xlsx` | Tài liệu theo mẫu | Đủ tiêu đề chuẩn; cột Nhóm ghi lẫn mã nhóm (`son-noi-that`), tên không dấu (`gach lat nen`), chữ hoa (`XI MĂNG`) | 5/5 dòng hợp lệ, 0 lỗi; nhận diện đúng nhóm cho cả 5 dòng |
| `T05-csv-dau-phay.csv` | Tài liệu theo mẫu | File CSV mã hoá UTF-8 có BOM, phân tách bằng dấu `,`, giá viết liền `185000` | 5/5 dòng hợp lệ, 0 lỗi |
| `T06-csv-cham-phay.csv` | Tài liệu theo mẫu | File CSV mã hoá UTF-8 không BOM, phân tách bằng dấu `;` (kiểu Excel Việt), giá `"1.350.000"`, ngày `15/12/2026` | 5/5 dòng hợp lệ, 0 lỗi |
| `T07-pdf-co-chu.pdf` | Tài liệu theo mẫu | File PDF A4 1 trang có bảng lưới 4 cột chuẩn, tiếng Việt có dấu, giá `175.000` | 5/5 dòng hợp lệ, 0 lỗi; đọc đúng chữ tiếng Việt có dấu |
| `T08-nhap-lai-doi-gia.xlsx` | Tài liệu theo mẫu | Cùng 10 vật liệu như `T01` (trùng tên, nhóm, hãng, quy cách), giá tăng +5% làm tròn nghìn, ngày `20/12/2026` | 10/10 dòng hợp lệ, 0 lỗi (xem mục Thử tay để đối chiếu cập nhật khi nhập sau `T01`) |

## Nhóm E: Tài liệu theo mẫu, phải báo lỗi (không nhập dòng nào)

| File | Chọn cách import | Trường hợp | Kết quả đúng |
|---|---|---|---|
| `E01-thieu-cot-don-gia.xlsx` | Tài liệu theo mẫu | Tiêu đề chuẩn nhưng thiếu cột bắt buộc `Đơn giá (đồng)*` | Hộp lỗi báo 1 lỗi chung: "Không thấy dòng tiêu đề đúng mẫu…"; không nhập dòng nào |
| `E02-loi-tung-dong.xlsx` | Tài liệu theo mẫu | 10 dòng dữ liệu (dòng 2–11): dòng 2–10 mỗi dòng sai 1 chỗ (tên trống, nhóm lạ, đơn vị sai, giá chữ/âm/thập phân, ngày `31/02/2026`, tên quá 200 ký tự, nhóm trống); dòng 11 hợp lệ | Hộp lỗi hiện đúng 9 lỗi ở dòng 2–10 đúng tên cột: dòng 2 Tên vật liệu "Bắt buộc, đang trống"; dòng 3 Nhóm "không có. Chọn 1 trong…"; dòng 4 Đơn vị "tính theo lít, file ghi 'thùng'"; dòng 5, 6, 7 Đơn giá "không phải số tiền nguyên đồng > 0"; dòng 8 Ngày báo giá "không phải ngày"; dòng 9 Tên vật liệu "Dài quá 200 ký tự"; dòng 10 Nhóm "Bắt buộc, đang trống". Dòng 11 không có lỗi nhưng **không nhập dòng nào** |
| `E03-trung-dong.xlsx` | Tài liệu theo mẫu | 4 dòng dữ liệu; dòng 4 trùng dòng 2 (cùng tên, nhóm, hãng, quy cách; khác hoa thường / dấu tiếng Việt và khác giá) | Hộp lỗi báo 1 lỗi ở dòng 4: "Trùng dòng 2 (cùng tên, nhóm, hãng, quy cách)"; không nhập dòng nào |
| `E04-chi-co-tieu-de.xlsx` | Tài liệu theo mẫu | Chỉ có dòng tiêu đề chuẩn, không có dòng dữ liệu nào | Hộp lỗi báo: "Bảng không có dòng dữ liệu nào dưới tiêu đề" |
| `E05-qua-300-dong.xlsx` | Tài liệu theo mẫu | Tiêu đề chuẩn + 300 dòng dữ liệu hợp lệ (tổng 301 dòng có chữ, vượt giới hạn 300 dòng) | Hộp lỗi báo vượt giới hạn: "File quá giới hạn (300 dòng / 10 trang): tách thành nhiều file" |
| `E06-excel-cu.xls` | Tài liệu theo mẫu | File Excel 97–2003 đuôi `.xls` | Báo lỗi ngay khi tải lên: `.xls (Excel 97-2003) chưa hỗ trợ: mở bằng Excel rồi lưu lại dạng .xlsx` |
| `E07-sai-loai-file.docx` | Tài liệu theo mẫu | File đuôi `.docx` không thuộc định dạng hỗ trợ | Báo lỗi ngay khi tải lên: `Chỉ nhận Excel (.xlsx), CSV hoặc PDF` |
| `E08-pdf-scan-khong-chu.pdf` | Tài liệu theo mẫu | PDF chỉ vẽ khung bảng, không có lớp chữ (giả lập file scan) | Báo lỗi ngay khi tải lên: `PDF không có chữ (ảnh scan): chưa hỗ trợ OCR…` |
| `E09-pdf-qua-10-trang.pdf` | Tài liệu theo mẫu | PDF 11 trang có bảng hợp lệ (vượt giới hạn 10 trang) | Hộp lỗi báo vượt giới hạn: "File quá giới hạn (300 dòng / 10 trang): tách thành nhiều file" |

## Nhóm A: Import qua AI (báo giá không theo mẫu)

| File | Chọn cách import | Trường hợp | Kết quả đúng |
|---|---|---|---|
| `A01-bao-gia-dai-ly-gach-son.xlsx` | Import qua AI | Đầu trang có tên đại lý, SĐT, "BÁO GIÁ"; bảng `STT, Tên hàng, ĐVT, Đơn giá, Ghi chú`; gạch có dòng `hộp` 1,44 m², sơn theo `thùng 18L` / `lon 5L`, giá kèm chữ `đ`, 1 dòng trống giá, dòng cuối ghi chú VAT 8 % | AI tóm tắt có gạch và sơn; hỏi quy đổi `thùng` / `lon` sang `lít`, dòng `hộp` sang `m2`, dòng thiếu giá (nhập giá hay lấy giá Sở XD hay bỏ); không đưa dòng ghi chú VAT 8 % vào danh sách vật liệu |
| `A02-nhieu-sheet-theo-nhom.xlsx` | Import qua AI | 3 sheet `Gạch`, `Sơn`, `Thạch cao` (không có cột nhóm); sheet `Sơn` trộn cả sơn lót và sơn phủ | AI tự suy ra nhóm theo từng sheet, tách riêng **Sơn lót nội/ngoại thất** và **Sơn phủ nội/ngoại thất** đúng từng dòng (không gộp cả sheet 1 nhóm); hỏi xác nhận đơn vị giá sơn nếu chưa rõ |
| `A03-ncc-pdf-2-trang.pdf` | Import qua AI | PDF 2 trang bảng có lưới, trang 2 nối tiếp bảng không lặp tiêu đề; 12 dòng gồm gạch và keo dán gạch theo `bao 25 kg` / `bao 20 kg` | AI ghép các dòng trang 2 chung kiểu cột với trang 1 đủ 12 dòng; keo bán theo bao → AI hỏi quy đổi về `đồng/kg` (hoặc quy đổi khi người dùng đồng ý) |
| `A04-thieu-nhom-mo-ho.csv` | Import qua AI | CSV `Tên,Giá,Ghi chú` gồm 6 dòng tên ngắn mơ hồ (`Keo`, `Bột trét`, `Sơn trắng 18L`, `Tấm 9mm`, `Xi PCB40`, `Gạch 30x60`) | AI hỏi rõ nhóm của từng dòng chưa chắc (gạch ốp hay lát, sơn nội hay ngoại thất, keo dán gạch hay keo khác…), không tự đoán bừa |
| `A05-co-dong-ngoai-danh-muc.xlsx` | Import qua AI | 7 dòng gồm 4 dòng thuộc nhóm trong app (gạch, sơn, xi măng, bột bả) và 3 dòng ngoài danh mục (`Thép D10`, `Ống PPR 25`, `Dây điện 2.5`) | AI báo 3 dòng ngoài danh mục và loại khỏi bảng (hoặc hiện dòng đỏ / bỏ chọn ở bảng xem trước), cho nhập 4 dòng hợp lệ còn lại |
| `A06-gia-co-vat-va-khoang-trang.xlsx` | Import qua AI | Bảng có cả 2 cột `Giá chưa VAT` và `Giá có VAT`; giá có khoảng trắng chen giữa (`"1 85,000"`), đơn vị `M2` | AI chọn cột **Giá chưa VAT** (đúng quy ước app lưu giá chưa VAT), đọc đúng số tiền bỏ khoảng trắng; nếu chưa chắc sẽ hỏi lại người dùng |

## Thử tay (không có file mẫu hoặc cần thao tác nối tiếp)

1. **File vượt 10 MB**: tạo / chọn bất kỳ file `.xlsx` hoặc `.pdf` dung lượng > 10 MB và tải lên → hệ thống chặn lỗi 413 `"File quá 10 MB"`.
2. **Nhập trùng cùng một file**: nhập `T01-dung-mau-day-du.xlsx` lần 1 thành công, sau đó chọn lại đúng file `T01-dung-mau-day-du.xlsx` và nhập lần 2 → hiện cảnh báo `"File này đã được nhập lúc …"`.
3. **Nhập lại để cập nhật giá**: sau khi đã nhập `T01-dung-mau-day-du.xlsx`, nhập tiếp `T08-nhap-lai-doi-gia.xlsx` → kết quả báo **cập nhật 10, tạo mới 0**, đơn giá 10 vật liệu tăng theo giá mới.

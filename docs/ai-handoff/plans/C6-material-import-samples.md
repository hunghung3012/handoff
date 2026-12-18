# Kế hoạch: Bộ file mẫu thử Import vật liệu (theo mẫu + qua AI)

- Mã nghiệp vụ: C6 (số 12–13, [spec](../../01-requirements/features/c1-material-import.md), [ADR-0013](../../04-decisions/0013-ai-material-import-mapping.md))
- Nhánh: `chore/C6-material-import-samples` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md).

## 1. Mục tiêu (người dùng thấy gì)
hung mở trang quản lý vật liệu (`/dev/materials`, tab **Của tôi** → nút **Import**) và thử nhập lần lượt từng file trong
`data/samples/material-import/`. Mỗi file ứng với 1 trường hợp, `README.md` trong thư mục đó ghi rõ: chọn cách nào
(Tài liệu theo mẫu / Import qua AI), kết quả đúng phải thấy là gì (số dòng nhập được, hoặc lỗi nào ở dòng / cột nào,
hoặc AI phải hỏi gì). File được **sinh bằng script** (chạy lại ra y nội dung), và có **test** đọc chính các file đã
commit qua bộ đọc thật của estimator, để file mẫu không lệch khi code đổi.

Không sửa logic import. Thấy file mẫu nào cho kết quả khác mô tả ở mục 4 → đó là lỗi code hoặc kế hoạch: **dừng, hỏi**,
không sửa code import, không sửa kỳ vọng cho khớp.

## 2. Phạm vi
Được sửa / thêm:
- `services/estimator/scripts/make_import_samples.py` (mới)
- `data/samples/material-import/**` (mới: các file mẫu + `README.md`)
- `services/estimator/tests/test_import_samples.py` (mới)
- `docs/01-requirements/features/c1-material-import.md` (thêm mục "File mẫu thử"), `data/README.md` (thêm 1 dòng bảng)

Không được sửa: mọi file trong `services/estimator/src/`, `services/gateway/`, `services/assistant/`, `apps/mobile/`,
`pyproject.toml` / `uv.lock` (không thêm thư viện: đã có `openpyxl`, `reportlab`, `pdfplumber`).

## 3. Hiện trạng code (đọc trước khi làm)
| File | Đang làm gì |
|---|---|
| `services/estimator/src/estimator/material_import.py` | `COLUMNS` (12 cột, thứ tự + tên tiêu đề + `aliases`), `extract_tables` (đọc xlsx/csv/pdf, giới hạn 10 MB, 300 dòng, 10 trang PDF, `.xls` báo lỗi riêng, PDF không chữ báo lỗi), `parse_template` (tìm dòng tiêu đề trong 10 dòng đầu, kiểm từng ô, trùng dòng theo tên + nhóm + hãng + quy cách, **có lỗi là không nhập dòng nào**), `template_xlsx` (file mẫu tải về). |
| `services/estimator/src/estimator/catalog_import/parse.py` | `parse_price`: nhận `185000`, `185.000`, `1,350,000`, `7 ,963` (khoảng trắng trong số); không nhận `185k`, `12.5`, số âm. |
| `services/estimator/src/estimator/main.py` | `_import_categories()` → 10 nhóm thật (bảng dưới). |
| `services/estimator/src/estimator/documents.py` | `_fonts()` đăng ký font Be Vietnam Pro (`assets/fonts/`) cho reportlab, trả tên font. PDF có tiếng Việt phải dùng font này (Helvetica mặc định mất dấu). |
| `services/estimator/tests/test_material_import.py` | Cách dựng xlsx (`openpyxl.Workbook`) và PDF bảng (`SimpleDocTemplate` + `Table` + `_fonts()`) để học theo. |
| `services/gateway/src/modules/material-imports/material-imports.service.ts` | `commit`: dòng trùng khoá (tên + nhóm + hãng + quy cách, bỏ dấu) với vật liệu đã có của thợ → **cập nhật**, không thì tạo mới; file cùng sha256 đã nhập trước đó → cảnh báo "File này đã được nhập lúc …". File > 10 MB → 413 ở gateway. |

Nhóm vật liệu thật (cột Nhóm nhận **tên** hoặc **mã**, so khớp bỏ dấu, không phân biệt hoa thường):

| Mã | Tên | Đơn vị |
|---|---|---|
| `gach-lat-nen` | Gạch lát nền | m2 |
| `gach-op-tuong` | Gạch ốp tường | m2 |
| `son-noi-that` | Sơn phủ nội thất | lít |
| `son-lot-noi-that` | Sơn lót nội thất | lít |
| `son-ngoai-that` | Sơn phủ ngoại thất | lít |
| `son-lot-ngoai-that` | Sơn lót ngoại thất | lít |
| `bot-ba-noi-that` | Bột bả nội thất | kg |
| `tam-thach-cao` | Tấm thạch cao | m2 |
| `xi-mang` | Xi măng | kg |
| `keo-dan-gach` | Keo dán gạch | kg |

Tiêu đề chuẩn (đúng như file mẫu tải về): `Tên vật liệu*`, `Nhóm*`, `Đơn vị`, `Đơn giá (đồng)*`, `Mã SP`, `Hãng`,
`Quy cách`, `Màu`, `Xuất xứ`, `Nhà cung cấp`, `Ngày báo giá`, `Ghi chú` (dấu `*` = bắt buộc).

## 4. Các bước (mỗi bước 1 commit)

### [1] Script sinh file mẫu
`services/estimator/scripts/make_import_samples.py`, chạy: `cd services/estimator && uv run python scripts/make_import_samples.py`
(tham số tuỳ chọn `--out <thư mục>`, mặc định `<repo>/data/samples/material-import/`).
- Mỗi file 1 hàm nhỏ `def t01_...(out: Path)`; danh sách `SAMPLES` ở cuối gom tất cả. Ghi đè file cũ.
- Dữ liệu viết thẳng trong script (không đọc mạng, không random). Tên vật liệu, hãng, giá trông như thật
  (Viglacera, Prime, Đồng Tâm, Dulux, Jotun, Kova, Vĩnh Tường, Gyproc, Hà Tiên, Weber…), giá đồng hợp lý.
- PDF: reportlab + font từ `estimator.documents._fonts()` (import trong script; script chạy trong venv estimator).
- Không sinh file > 10 MB (gateway chặn 413, không đáng commit). Ghi trường hợp đó vào README dạng "thử tay".
- In ra danh sách file đã ghi.

Sinh **đủ các file sau** (tên file đúng như bảng, dữ liệu đúng như mô tả):

**Nhóm T: Tài liệu theo mẫu, nhập được**

| File | Nội dung | Kết quả đúng |
|---|---|---|
| `T01-dung-mau-day-du.xlsx` | Sheet `Vật liệu`, đủ 12 cột tiêu đề chuẩn, 10 dòng, mỗi dòng 1 nhóm khác nhau (đủ 10 nhóm). Giá trộn kiểu: ô số `185000`, chữ `"185.000"`, chữ `"1,350,000"`. Ngày báo giá trộn: chữ `15/12/2026`, chữ `2026-12-10`, **ô kiểu ngày Excel** (`datetime.date(2026,12,1)`), và vài ô trống. Có cả sheet `Nhóm vật liệu` như file mẫu (tên, đơn vị, mã). | 10 dòng, 0 lỗi |
| `T02-chi-cot-bat-buoc.xlsx` | Chỉ 3 cột `Tên vật liệu*`, `Nhóm*`, `Đơn giá (đồng)*`, 5 dòng (không có cột Đơn vị: lấy theo nhóm). | 5 dòng, 0 lỗi |
| `T03-tieu-de-khac-ten.xlsx` | 3 dòng đầu là tên cửa hàng / địa chỉ / "BẢNG GIÁ THÁNG 12/2026", **dòng 4 là tiêu đề** dùng tên khác: `Tên hàng`, `Loại`, `ĐVT`, `Giá`, `Mã hàng`, `Thương hiệu`, `Kích thước`, `NCC`. 6 dòng dữ liệu, ĐVT viết `m²`, `M2`, `lit`, `Lít`, `kg`. | 6 dòng, 0 lỗi |
| `T04-nhom-ghi-ma-hoac-khong-dau.xlsx` | Đủ tiêu đề chuẩn; cột Nhóm ghi lẫn mã (`son-noi-that`), tên không dấu (`gach lat nen`), chữ hoa (`XI MĂNG`). 5 dòng. | 5 dòng, 0 lỗi |
| `T05-csv-dau-phay.csv` | UTF-8 **có BOM**, dấu `,`, tiêu đề chuẩn, giá dạng `185000` (không phân cách, vì `,` là dấu tách cột). 5 dòng. | 5 dòng, 0 lỗi |
| `T06-csv-cham-phay.csv` | UTF-8 không BOM, dấu `;` (kiểu Excel Việt), giá `"1.350.000"`, ngày `15/12/2026`. 5 dòng. | 5 dòng, 0 lỗi |
| `T07-pdf-co-chu.pdf` | PDF A4 1 trang, 1 bảng có lưới, 4 cột đầu tiêu đề chuẩn (`Tên vật liệu*`, `Nhóm*`, `Đơn vị`, `Đơn giá (đồng)*`), 5 dòng, giá `175.000`. Font tiếng Việt. | 5 dòng, 0 lỗi |
| `T08-nhap-lai-doi-gia.xlsx` | **Cùng 10 dòng T01** (cùng tên, nhóm, hãng, quy cách), chỉ đổi giá (+5 %, làm tròn nghìn) và ngày báo giá `20/12/2026`. | 10 dòng, 0 lỗi; nhập sau T01 → "cập nhật 10, tạo mới 0" |

**Nhóm E: Tài liệu theo mẫu, phải báo lỗi (không nhập dòng nào)**

| File | Nội dung | Lỗi đúng phải thấy (chuỗi con của `message`) |
|---|---|---|
| `E01-thieu-cot-don-gia.xlsx` | Tiêu đề chuẩn nhưng **bỏ cột** `Đơn giá (đồng)*`, 3 dòng. | 1 lỗi chung: `Không thấy dòng tiêu đề đúng mẫu` |
| `E02-loi-tung-dong.xlsx` | Tiêu đề chuẩn, 10 dòng dữ liệu (dòng file 2–11), mỗi dòng 1 lỗi theo thứ tự: (2) Tên trống; (3) Nhóm `Ống nước PPR`; (4) Sơn phủ nội thất, Đơn vị `thùng`; (5) giá `185k`; (6) giá `-50000`; (7) giá `12.5`; (8) ngày `31/02/2026`; (9) tên dài 210 ký tự; (10) Nhóm trống; (11) **1 dòng đúng**. | Đúng 9 lỗi, mỗi lỗi đúng dòng 2–10 + đúng cột: `Bắt buộc, đang trống` (Tên vật liệu, dòng 2), `không có. Chọn 1 trong` (Nhóm, 3), `tính theo lít, file ghi 'thùng'` (Đơn vị, 4), `không phải số tiền nguyên đồng` (Đơn giá, 5, 6, 7), `không phải ngày` (Ngày báo giá, 8), `Dài quá 200 ký tự` (Tên vật liệu, 9), `Bắt buộc, đang trống` (Nhóm, 10). Dòng 11 không lỗi nhưng `rows` rỗng (có lỗi là không nhập). |
| `E03-trung-dong.xlsx` | 4 dòng; dòng 4 trùng dòng 2 (cùng tên, nhóm, hãng, quy cách; khác giá, khác **hoa thường / dấu** ở tên để thử so khớp bỏ dấu). | 1 lỗi ở dòng 4: `Trùng dòng 2` |
| `E04-chi-co-tieu-de.xlsx` | Chỉ dòng tiêu đề chuẩn. | `Bảng không có dòng dữ liệu nào` |
| `E05-qua-300-dong.xlsx` | Tiêu đề chuẩn + 300 dòng dữ liệu hợp lệ (tổng 301 dòng có chữ). | `File quá giới hạn (300 dòng` |
| `E06-excel-cu.xls` | Bytes bất kỳ (vd. `b"\xd0\xcf\x11\xe0" + b"\0"*508`, đầu file OLE), đuôi `.xls`. | `ImportFileError`: `.xls (Excel 97-2003) chưa hỗ trợ` |
| `E07-sai-loai-file.docx` | Bytes bất kỳ đuôi `.docx`. | `ImportFileError`: `Chỉ nhận Excel (.xlsx), CSV hoặc PDF` |
| `E08-pdf-scan-khong-chu.pdf` | PDF chỉ có hình vẽ (vd. vài hình chữ nhật xám giả bảng), **không có text**. | `ImportFileError`: `PDF không có chữ` |
| `E09-pdf-qua-10-trang.pdf` | 11 trang, mỗi trang 1 bảng tiêu đề chuẩn 4 cột + 3 dòng hợp lệ (tên khác nhau). | `File quá giới hạn` (vượt 10 trang) |

**Nhóm A: Import qua AI (file báo giá "bẩn", không đúng mẫu)** — test chỉ kiểm `extract_tables` đọc được;
kết quả AI ghi ở README để hung tự đối chiếu khi chạy với Gemini.

| File | Nội dung | AI phải làm (ghi vào README, không test tự động) |
|---|---|---|
| `A01-bao-gia-dai-ly-gach-son.xlsx` | Đầu trang tên đại lý, SĐT, "BÁO GIÁ"; bảng `STT, Tên hàng, ĐVT, Đơn giá, Ghi chú`; 8 dòng: 5 gạch (ĐVT `m2`, có dòng `hộp` 1,44 m2), 3 sơn ĐVT `thùng 18L` / `lon 5L`; giá dạng `185.000đ`; 1 dòng giá trống; dòng cuối "Giá trên chưa gồm VAT 8 %". | Tóm tắt: gạch + sơn; hỏi quy đổi thùng / lon sang lít, dòng hộp sang m2, dòng thiếu giá (điền hay lấy giá Sở XD hay bỏ); không lấy dòng ghi chú VAT làm vật liệu. |
| `A02-nhieu-sheet-theo-nhom.xlsx` | 3 sheet `Gạch`, `Sơn`, `Thạch cao`; mỗi sheet bảng `Mã | Sản phẩm | Quy cách | Giá bán` (không có cột nhóm, nhóm suy ra từ tên sheet). 4 dòng / sheet. Sheet Sơn có cả sơn lót và sơn phủ trộn lẫn. | Ghép nhóm theo sheet; tách sơn lót / sơn phủ đúng dòng (không gán cả sheet 1 nhóm); hỏi đơn vị giá sơn nếu không rõ. |
| `A03-ncc-pdf-2-trang.pdf` | PDF 2 trang, bảng có lưới, tiêu đề `Mã hàng | Tên sản phẩm | Hãng | Kích thước | ĐVT | Đơn giá (VNĐ)`; trang 2 tiếp bảng **không lặp tiêu đề**; 12 dòng gạch ốp / lát + keo dán gạch (bao 25 kg). | Ghép bảng trang 2 như trang 1; keo theo bao 25 kg → hỏi hoặc quy đổi về đồng/kg khi người dùng đồng ý. |
| `A04-thieu-nhom-mo-ho.csv` | CSV `Tên,Giá,Ghi chú`; 6 dòng tên mơ hồ: "Keo", "Bột trét", "Sơn trắng 18L", "Tấm 9mm", "Xi PCB40", "Gạch 30x60". | Hỏi nhóm cho từng dòng không chắc (gạch ốp hay lát, sơn nội hay ngoại thất, keo gì…), không tự đoán bừa. |
| `A05-co-dong-ngoai-danh-muc.xlsx` | 7 dòng: 4 dòng hợp lệ (gạch, sơn, xi măng) + 3 dòng không có nhóm trong app: "Thép D10", "Ống PPR 25", "Dây điện 2.5". | Báo 3 dòng không thuộc nhóm nào và loại khỏi bảng (dòng lỗi đỏ / bỏ chọn), nhập 4 dòng còn lại. |
| `A06-gia-co-vat-va-khoang-trang.xlsx` | Bảng có 2 cột giá `Giá chưa VAT` và `Giá có VAT`; một số ô giá có khoảng trắng chen giữa kiểu PDF (`"1 85,000"`), đơn vị `M2`. 5 dòng. | Chọn cột **chưa VAT** (app lưu giá chưa VAT); nếu không chắc thì hỏi. |

### [2] Chạy script, commit các file đã sinh + README
- `data/samples/material-import/README.md`: mở đầu 3 dòng (file để làm gì, cách sinh lại, nơi bấm Import), rồi
  **3 bảng** (T, E, A) đúng cột: File · Chọn cách import · Trường hợp · Kết quả đúng. Kết quả viết bằng lời người dùng
  thấy trên app (vd. "Hộp lỗi: dòng 5 cột Đơn giá — '185k' không phải số tiền…"), không viết tên hàm.
- Thêm mục "Thử tay" cuối README: file > 10 MB (dự kiến 413 "File quá 10 MB"); nhập T01 hai lần (lần 2 có cảnh báo
  "File này đã được nhập lúc …"); nhập T01 rồi T08 (cập nhật 10, tạo mới 0).
- Commit cả file nhị phân đã sinh (đều nhỏ, < 200 KB mỗi file; kiểm lại trước khi commit).

### [3] Test giữ file mẫu đúng với code
`services/estimator/tests/test_import_samples.py`:
- Đọc file **đã commit** trong `data/samples/material-import/` (đường dẫn từ `Path(__file__)`), không sinh lại.
- Nhóm T: `parse_template(name, bytes, _import_categories())` → `errors == []`, `len(rows)` đúng bảng bước [1].
  T01 kiểm thêm: giá `"1,350,000"` → `1350000`, ô ngày Excel → chuỗi ISO, đủ 10 nhóm khác nhau.
- Nhóm E: E01–E05, E09 → `rows == []` và có lỗi chứa đúng chuỗi ở bảng; E02 kiểm **từng** lỗi (dòng, cột, chuỗi) như bảng.
  E06–E08 → `pytest.raises(ImportFileError, match=...)`.
- Nhóm A: `extract_tables` không lỗi; A02 có 3 sheet; A03 đọc được ≥ 12 dòng dữ liệu từ 2 trang.
- 1 test chạy script vào `tmp_path` (`--out`) rồi so **tập tên file** sinh ra với tập file đã commit (không so byte:
  xlsx có thời gian trong file).
- Dùng `parametrize` theo bảng kỳ vọng viết 1 lần ở đầu file test, không lặp code.

### [4] Docs
- `docs/01-requirements/features/c1-material-import.md`: thêm mục `## File mẫu thử` 2–3 dòng trỏ tới
  `data/samples/material-import/README.md` + lệnh sinh lại.
- `data/README.md`: thêm dòng bảng `samples/material-import/` · File mẫu thử Import vật liệu (C6) · người thử tay, test estimator.

## 5. Test bắt buộc
- `cd services/estimator && uv run pytest tests/test_import_samples.py` xanh, rồi `scripts/test-all.ps1` xanh.
- `uv run ruff check scripts tests` sạch (script nằm trong `services/estimator/scripts/`).

## 6. Docs
Như bước [4]. Không sửa doc khác.

## 7. Tiêu chí xong
- [ ] Đủ 8 file T, 9 file E, 6 file A, đúng tên; script chạy lại sinh ra đúng tập file đó.
- [ ] Mọi file T nhập được đúng số dòng; mọi file E ra đúng lỗi như bảng (test chứng minh).
- [ ] PDF hiển thị đúng tiếng Việt có dấu (mở thử 1 file thấy chữ đúng; `extract_tables` đọc ra chữ có dấu).
- [ ] README đủ 3 bảng + mục Thử tay, viết theo những gì người dùng thấy trên app.
- [ ] Không file nào trong `src/`, gateway, assistant, mobile bị sửa (`git diff --stat main...` chỉ có file ở mục 2).
- [ ] Báo cáo `docs/ai-handoff/reports/C6-material-import-samples.md` theo PROTOCOL mục 6.

## 8. Ngoài phạm vi
- Sửa / cải thiện logic import, prompt AI, giao diện.
- File cho trang quản trị nạp công bố giá Sở XD (J1, `admin_prices`): việc khác, cần kế hoạch riêng nếu hung muốn.
- File > 10 MB, file scan cần OCR thật.

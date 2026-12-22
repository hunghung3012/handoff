# So sánh trợ lý: Codex CLI (gpt-6.3-astra, low) vs DeepSeek (deepseek-v4.1-flash)

Ngày 22/12/2026, máy hung. Gọi thẳng `MaterialAdvisor` / `MaterialImporter` (cùng prompt `material-advisor/1.5.0`,
`material-import/1.3.1`) với catalog thật (estimator, Hà Nội), không qua app. Dự án giả 2 khu vực:
Phòng khách 5×4×3 m (sàn 20 m²), WC 2×1,5×2,6 m (tường 6 m²); công việc lấy từ `/catalog/works`.

**Lưu ý:** trợ lý không ra số lượng / tiền (AGENTS.md luật 4). Số lượng + hao hụt do estimator tính khi áp vào dự toán,
nên không chấm phần đó. Giá dưới đây là đơn giá catalog của vật liệu được chọn.

## (a) Chat gợi ý vật liệu
Lượt 1: "Lát sàn phòng khách 20m2 và ốp tường WC 6m2, tầm trung, tông sáng." Cả hai hỏi lại → lượt 2 cùng câu trả lời:
"Phòng khách: gạch lát nền 60x60 men bóng vân đá trắng, không làm trần, không sơn. WC: chỉ ốp tường gạch trắng 30x60,
sàn WC giữ nguyên. Phân khúc trung bình. Yêu cầu đúng rồi, gợi ý luôn."

| | Codex | DeepSeek |
|---|---|---|
| Lượt 1 (hỏi lại) | 17,1 s · 0 lần tra · 4 câu hỏi (phong cách, bề mặt, khổ sàn, khổ ốp WC) | 12,1 s · 0 lần tra · 4 câu hỏi (phong cách, khổ sàn, bề mặt, hãng) |
| Lượt 2 (danh sách) | 27,0 s · 5 lần tra catalog | 15,0 s · 6 lần tra catalog |
| Số dòng | 4: gạch sàn + xi măng (phòng khách), gạch ốp + xi măng (WC) | 2: gạch sàn, gạch ốp (không có xi măng) |
| Mã có thật / bị loại | 4/4 có thật, 0 bị loại | 2/2 có thật, 0 bị loại |

### Danh sách
| | Codex | DeepSeek |
|---|---|---|
| Sàn phòng khách | `gach-lat-nen:d0ec6b9a5e` Gạch lát Ceramic in KTS, mài cạnh men bóng, Matt. Nhóm BIIa — 352.800 đ/m² (tự ghi "giá cao hơn tầm trung, chưa kiểm chứng") | `gach-lat-nen:75a083b2f1` Gạch lát ceramic 60*60 cm — 158.000 đ/m² |
| Xi măng lát sàn | `xi-mang:35e026d062` Xi măng Hoàng Long PCB30 bao — 1.350 đ/kg | — |
| Ốp tường WC | `gach-op-tuong:4c803335c3` Gạch ốp vân đá khuôn phẳng, khuôn vát CERAMIC 30*60 cm — 180.000 đ/m² | cùng mã — 180.000 đ/m² |
| Xi măng ốp | `xi-mang:35e026d062` (dùng chung) | — |

### Nguyên văn lời nhắn cuối
**Codex**
> Tôi đề xuất vật liệu cho hai khu vực như sau.
>
> • Phòng khách 20 m² – Gạch Ceramic TTC 60×60 cm, chọn phiên bản men bóng.
> • Tường WC 6 m² – Gạch Ceramic vân đá 30×60 cm, phân khúc trung bình.
> • Xi măng Hoàng Long PCB30 dùng chung cho hai hạng mục.
>
> Lưu ý: Catalog chưa có mẫu ghi rõ vân đá trắng 60×60 và gạch trắng 30×60. Tôi chọn tạm mẫu gần nhất, anh/chị cần kiểm tra màu thực tế trước khi chốt. Gạch TTC có giá cao hơn phân khúc trung bình và chưa được kiểm chứng.
>
> Giữ nguyên sàn WC, không làm trần hay sơn. Anh/chị xem và chỉnh danh sách đề xuất bên dưới nhé.

**DeepSeek**
> Tôi gợi ý danh sách theo đúng phạm vi anh/chị nêu — chỉ lát sàn Phòng khách và ốp tường WC, không trần, không sơn, sàn WC giữ nguyên:
>
> 1. Phòng khách — sàn, lát gạch: Gạch lát ceramic 60×60 cm (NPG Hưng Yên). Catalog chưa có sản phẩm ghi rõ men bóng vân đá trắng 60×60, nên tôi chọn tạm ceramic 60×60 màu sáng, giá dưới trung vị nhóm. Nếu khách cần vân đá thật, tôi đổi sang 80×80 vân đá được (lệch kích thước).
> 2. WC — tường, ốp gạch: Gạch ốp vân đá khuôn phẳng/vát CERAMIC 30×60 cm, tông sáng, đúng kích thước, phân khúc trung bình.
>
> Danh sách chỉ là đề xuất, anh/chị xem và sửa trực tiếp trên giao diện nếu cần. Lưu ý WC là khu ướt: nên chọn gạch men mờ/nhám cho sàn (sàn đang giữ nguyên) và bảo đảm chống thấm chân tường trước khi ốp.

### Đánh giá (a)
| Tiêu chí | Codex | DeepSeek |
|---|---|---|
| Đủ vật liệu của công việc | **Tốt hơn**: thêm xi măng (công việc lát / ốp gạch trong catalog có vật liệu `cement_pcb30`) | Thiếu xi măng (estimator dùng mặc định nếu thiếu) |
| Hợp "tầm trung" | Kém: chọn gạch sàn 352.800 đ/m² (có nói thẳng là vượt tầm trung) | **Tốt hơn**: 158.000 đ/m², dưới trung vị nhóm |
| Trung thực / không bịa | **Tốt hơn**: nói rõ catalog không có "vân đá trắng" / "gạch trắng", cần kiểm màu | Có chỗ khẳng định không có trong dữ liệu: "màu sáng NPG Hưng Yên", "tông sáng" (tên sản phẩm không ghi màu) |
| Hỏi lại | Hợp lý (4 câu, có hỏi khổ gạch ốp WC) | Hợp lý (4 câu, có hỏi hãng) |
| Tiếng Việt | Chuẩn, gọn; "Nhóm BIIa" thô (lấy từ tên catalog) | Chuẩn, có thêm lời khuyên chống thấm hữu ích |
| Tốc độ | 17 s + 27 s | **12 s + 15 s** |

## (b) Nhập vật liệu từ `A01-bao-gia-dai-ly-gach-son.xlsx`
**Codex:** 19,7 s, 0 lần tra. Ghép đúng bảng "Báo giá" dòng 5–12, cột Tên / ĐVT / Đơn giá / Ghi chú; 8 dòng, **2 nhập được
ngay**, 6 dòng còn vướng: nhóm của gạch granite (R5), giá theo "hộp" / "thùng 18L" / "lon 5L" cần quy đổi (R7, R10–R12),
thiếu giá (R9). Hỏi đúng 3 câu cho đúng các chỗ đó, không tự đoán giá (luật 4). Lời nhắn:
> Tôi đã ghép cột cho 8 vật liệu, gồm 5 dòng gạch và 3 dòng sơn. Tôi dùng cột Đơn giá, chưa gồm VAT 8%. Gạch sân vườn (Báo giá!R9) đang thiếu giá. Tôi cần anh/chị xác nhận nhóm gạch granite và đơn vị giá của 4 dòng có quy cách đóng gói.

(Lượt chạy thật qua app trước đó với cùng file: 24 s, 3/8 dòng nhập được ngay — mỗi lượt model ghép hơi khác.)

**DeepSeek:** dừng theo yêu cầu của hung, chưa có kết quả. Lần chạy trước bị quá giờ 120 s ở đúng lượt này
(`ReadTimeout`); lần chạy lại đã chờ hơn 1,5 phút thì hung bảo dừng.

## Kết luận
- **Codex** chọn vật liệu đủ hơn (có xi măng), nói thật về chỗ catalog thiếu, nhập file ổn và nhanh (~20 s) — hợp làm trợ
  lý chính như hung đã chốt. Điểm trừ: lần này chọn gạch sàn đắt hơn tầm trung, và chat chậm hơn DeepSeek ~1,6 lần.
- **DeepSeek** chat nhanh hơn, chọn giá sát tầm trung hơn, nhưng thiếu xi măng, có câu mô tả màu không có trong dữ liệu,
  và nhập file rất chậm / quá giờ.
- Một lần chạy mỗi bên, chưa đủ để kết luận thống kê; kết quả mỗi lượt có thể khác.

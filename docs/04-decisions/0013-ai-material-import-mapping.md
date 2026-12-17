# ADR-0013: Nhập vật liệu qua AI: AI trả cách ghép cột, estimator dựng bảng và kiểm nguồn từng giá

- Trạng thái: Đã chốt (2026-12-17). Bản thử ở trang `/dev/materials`, chưa gắn menu.

## Bối cảnh
Thợ có báo giá đại lý dạng Excel / PDF đủ kiểu, không theo mẫu. hung muốn 2 cách nhập: "theo mẫu" (sai định dạng thì báo)
và "qua AI" (AI hỏi chỗ thiếu, điền theo yêu cầu, rồi mới nhập). Luật 4: LLM không tự ra số tiền; luật 5: người xác nhận.
Cho AI trả nguyên bảng vật liệu thì: file 300 dòng → câu trả lời rất dài, chậm, và không kiểm được AI có chép sai /
bịa giá hay không.

## Quyết định
- **AI không trả bảng.** Assistant (`/material-import/chat`, bộ prompt `prompts/material_import/` có version riêng) trả
  `mappings` (bảng nào, dòng nào, cột nào là trường nào, nhóm của khối dòng), `patches` (ô sửa theo lời người dùng),
  `excluded` (dòng bỏ), câu hỏi, `ready`. Assistant kiểm hình thức (bảng / dòng / cột / nhóm / mã Sở XD có thật).
- **Estimator dựng bảng từ chính file gốc** (`/materials/import/apply`) và kiểm **nguồn từng giá**:
  ô trong file → `document`; số người dùng gõ trong chat → `user` (phải thấy đúng số đó trong tin nhắn, hiểu "185k",
  "1,2 triệu"); tham khảo Sở XD → `catalog` (mã có thật, cùng nhóm, lấy đúng giá công bố, không lấy số AI ghi).
  Giá không qua được → bỏ, ghi lưu ý. Đơn vị file khác đơn vị nhóm → chặn, trừ khi người dùng tự báo giá theo đơn vị nhóm.
- **Gateway giữ phiên** (`material_imports`: file đã đọc, hội thoại, trạng thái AI, bảng đã kiểm). Bấm Nhập → server nhập
  đúng các dòng nó đã kiểm, app chỉ gửi danh sách dòng bỏ chọn. Trùng tên + nhóm + hãng + quy cách → cập nhật giá.
- Vật liệu lưu `price_source` / `price_ref` / `source` / `import_batch_id` (migration 0021) để biết giá nào cần soát lại.
- Chưa OCR: PDF scan báo lỗi rõ. OCR (PaddleOCR / Docling) sau, cắm vào `extract_tables`.

## Hệ quả
- Câu trả lời của AI ngắn (vài chục dòng JSON) dù file dài; đổi model không đổi cách kiểm.
- AI ghép sai cột thì bảng sai theo, nhưng người dùng thấy ngay ở bảng xem trước (ô AI điền tô vàng, dòng lỗi tô đỏ).
- Tốn 1–3 lượt gọi LLM mỗi lần nhập (quota free của Gemini có hạn).

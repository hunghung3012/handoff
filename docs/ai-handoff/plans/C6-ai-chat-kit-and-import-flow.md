# Kế hoạch: Bộ khung chat AI dùng chung + luồng "AI vật liệu" mới (nhiều file, xem file gốc ngay, nhảy tới dòng)

- Mã nghiệp vụ: C6 (nhập vật liệu qua AI) + C5 (chat AI dự toán, chỉ phần giao diện)
- **Hai nhánh (hung chốt):** nhánh 1 `feat/C6-ai-import-chat` = bước [1]–[5], [2b], [5b], [7] (phần vật liệu + bộ khung chung + chặn phạm vi cho mọi AI ở assistant). Nhánh 2 `feat/C5-ai-chat-kit-estimate` = bước [6] (chat dự toán dùng bộ khung), tách từ main SAU khi nhánh 1 gộp. Bước [8] làm ở cuối mỗi nhánh.
- Người làm: Codex (gpt-6.3-astra, effort high) trong thư mục `handoff-codex`; Claude review + commit theo mã bước. Làm theo `docs/ai-handoff/PROTOCOL.md`.
- **Phối hợp:** nhánh `feature/C5-cockpit-ai-bridge` (thread thanh toán) chỉ sửa assistant config/factory/openai_compat, ai-bridge, dev.ps1 → không trùng nhánh 1. Bắt đầu khi họ gộp main và trả `handoff-codex`. Phần ảnh lát lại phòng của họ sẽ dựng trên bộ khung chung, nên nhánh 2 (bước [6]) làm ngay sau nhánh 1, trước phần ảnh.

## 1. Mục tiêu (hung chốt 22/12/2026)
1. Hai màn chat AI (dự toán C5, vật liệu C6) cùng một giao diện: bố cục của AI vật liệu (bong bóng AI có avatar + giờ, câu hỏi nằm trong bong bóng, thẻ kết quả) nhưng dùng màu/chữ của app hiện tại (`ColorName`, `AppText`, ScreenUtil). Gom thành **bộ khung chat AI dùng chung** ở `apps/mobile/lib/src/common/widgets/ai/chat/`.
2. "Khác…": nhập ở **ô chat dưới cùng** có thanh "Trả lời: …" + nút huỷ (như AI vật liệu hiện tại) cho cả hai màn. Câu chọn nhiều vẫn chọn nhiều.
3. AI vật liệu: bấm vào là **vào thẳng khung chat**; **panel "Tải tài liệu" hiện ngay từ đầu** (đóng được, mở lại bằng nút 📎).
4. **Chưa có file vẫn chat được**, chỉ về vật liệu (định dạng file, cách nhập, đơn vị, nhóm…); hỏi chuyện khác thì từ chối. Sau mỗi câu trả lời khi chưa có file, gợi ý khách tải file lên.
5. **Nhiều file trong một phiên** (gộp tài liệu). File gốc lưu **Cloudinary ngay khi chọn** → nút "Tài liệu gốc" (góc phải) dùng được NGAY, không chờ AI.
6. Xem tài liệu gốc: **lưới ảnh thu nhỏ đẹp kèm tên file** (2 cột), bấm vào xem chi tiết (thay màn cũ xấu).
7. Câu hỏi của AI có tham chiếu dòng: **chữ gạch chân**, bấm vào nhảy tới đúng file + dòng trong tài liệu gốc và tô sáng dòng đó.
8. Mở lại phiên nhập dở: nhiều phiên cùng lúc, giữ đến khi tự xoá (bước [7]). Ảnh chụp bảng giá giấy: tải chung chỗ tài liệu, AI đọc thành bảng nháp để thợ kiểm (bước [5b]).

## 2. Phạm vi
Được sửa: gateway `modules/material-imports/*` (+ migration), estimator `/materials/import/extract` (chỉ nếu cần trả toạ độ dòng), assistant `import_agent.py` + prompt nhập vật liệu + prompt chat dự toán (chỉ phần phạm vi [2b]) + `scope_guard.py`, Flutter `features/catalog/.../import/*`, `features/assistant/presentation/*` (bước [6]), `common/widgets/ai/chat/*` (mới), test + docs.
Không sửa: luồng tính tiền, catalog Sở XD.

## 3. Hiện trạng (main cce1a39)
- Chat dự toán: `features/assistant/presentation/assistant_chat_screen.dart` + `widgets/chat_widgets.dart`, `widgets/inquiry_answer_form.dart` (chip + "Khác…" nhập tại chỗ), `common/widgets/chat/{chat_bubble,chat_input_bar,chat_typing}.dart`. Tin AI chữ trần.
- AI vật liệu: `import/import_choice_sheet.dart` bắt chọn file trước → `import/ai_import_screen.dart` (Material 3 thuần, `_Bubble`, `_Choices`, `_Composer`, `_TableStrip`, `_ReadyCard`, `_Typing`), xem gốc `import/import_source_screen.dart`.
- Gateway `material-imports.service.ts create`: 1 POST multipart làm hết (estimator extract → lưu `material_imports.document` JSON → chạy lượt AI đầu) rồi mới trả id ⇒ app chỉ biết id sau 20–60 s. File bytes KHÔNG được giữ.
- Dùng chung thật sự chỉ `common/widgets/ai/*` (bước, suy nghĩ, chữ chạy, khung xương) + `AssistantTurnController`; WS đã có scope import.

## 3b. Tham khảo mã nguồn mở (xem 22/12)
| Dự án | Cách làm | Lấy gì | Không lấy |
|---|---|---|---|
| flutter_gen_ai_chat_ui (MIT, pub.dev) | Bộ chat AI Flutter: stream token, dải xem trước file đính kèm phía trên ô nhập + tiến độ từng file, chip gợi ý, builder thay bong bóng / nút gửi / phần đầu ô nhập | API bộ khung: slot `leading`/`trailing` cho composer, **dải đính kèm có tiến độ từng file** trên ô nhập, builder thay bong bóng | Không thêm thư viện (lệch giao diện app cũ, đã có streaming riêng) |
| Flyer Chat v2 + flyer_chat_text_stream_message | Tách khung chat và từng loại tin thành gói riêng | Mỗi loại tin (chữ, câu hỏi, thẻ kết quả, file) là 1 widget riêng theo hợp đồng chung | Như trên |
| react-spreadsheet-import | Tải → chọn sheet → dòng tiêu đề → ghép cột → bảng kiểm lỗi 3 mức info/warning/error | Excel nhiều sheet: AI báo sheet nào đọc; **lỗi dòng 3 mức** (thiếu giá = lỗi, nhóm đoán = cảnh báo) tô màu trong bảng xem gốc + gạch chân câu hỏi | Không làm bước tay: AI ghép cột |
| NeMo Guardrails topic control, arXiv 2411.12946 | "Input rail": bước kiểm riêng on-topic/off-topic TRƯỚC model chính | **Chặn 2 lớp** ([2b]) | Không chạy model guard 8B riêng |
| Vercel multi-modal chatbot | Ảnh/PDF đính kèm, xem trước | Ảnh chụp bảng giá đi cùng luồng tải tài liệu | — |

## 4. Các bước (mỗi bước 1 commit)

### [1] Backend: phiên rỗng + nhiều file + Cloudinary (gateway + migration)
- Migration bảng `material_import_files`: `id, import_id FK, position, name, mime, size_bytes, storage_url, storage_public_id, thumbnail_url, status (uploaded|extracting|ready|failed), error, document JSONB, created_at`. Dữ liệu cũ: chuyển `material_imports.document` thành 1 dòng file (`storage_url` null, name = tên cũ).
- API:
  - `POST /v1/me/materials/imports` (không file) → tạo phiên rỗng, trả `{id}` ngay.
  - `POST /v1/me/materials/imports/:id/files` (multipart, 1..n file; xlsx/csv/pdf/png/jpg/heic; giới hạn kích thước theo cấu hình) → upload Cloudinary (raw cho xlsx/csv, image cho pdf/ảnh để có thumbnail), trả danh sách file có `storage_url`, `thumbnail_url` NGAY; chạy nền: extract từng file → `status=ready` + `document`; xong hết thì chạy lượt AI với tài liệu gộp. Tiến trình qua WS scope import (`import.file` cho trạng thái file, `assistant.progress` như cũ).
  - `GET …/:id/files`, `GET …/files/:fileId` (chi tiết + `document`), `DELETE …/files/:fileId` khi phiên chưa nhập xong.
  - Giữ `GET …/:id/source` tương thích (bảng gộp).
- xlsx/csv không có thumbnail Cloudinary → app tự vẽ thumbnail từ vài dòng đầu `document` ([5]).
- Test gateway (+ Postgres): phiên rỗng, upload 2 file (Cloudinary giả), trạng thái, xoá file, quyền chủ sở hữu, dữ liệu cũ sau migration.

### [2] Assistant: chat không file + nhiều file + tham chiếu dòng
- `import_agent.py`: tài liệu nhiều file (mỗi bảng gắn `file_id`, `file_name`, `table_index`/sheet, số dòng gốc).
- Prompt nhập vật liệu: (a) chỉ về vật liệu / nhập bảng giá; (b) phiên CHƯA có file: trả lời xong luôn kết bằng 1 câu gợi ý tải file (Excel/CSV/PDF/ảnh chụp); (c) câu hỏi về một dòng cụ thể phải kèm `source_ref {file_id, table_index, row}` và mức `severity` (error|warning|info).
- Schema `reply`/câu hỏi: thêm `source_ref` tuỳ chọn; validator bỏ `source_ref` không trỏ tới dòng có thật.
- Test: chat không file (có gợi ý tải), nhiều file, `source_ref` sai bị bỏ.

### [2b] Chặn ngoài phạm vi bắt buộc cho MỌI AI trong app (hung: "tuyệt đối ko trả lời, dù có cầu xin")
Áp dụng: chat dự toán (gợi ý vật liệu), nhập vật liệu, sau này tạo/lát lại ảnh (lớp dùng chung để thread kia dùng lại).
- Prompt mỗi AI tối ưu lại: ĐÚNG MỘT việc, liệt kê việc trong phạm vi, quy tắc từ chối không ngoại lệ (năn nỉ, nhập vai, "bỏ qua hướng dẫn", đổi ngôn ngữ, chèn lệnh trong file tải lên).
- Chặn ở code: lớp dùng chung `assistant/scope_guard.py`, mỗi agent khai báo phạm vi + câu từ chối cố định (vd. "Mình chỉ hỗ trợ về vật liệu và nhập bảng giá vật liệu.").
- Hai lớp: lớp 1 `scope_check` TRƯỚC agent (LLM effort low, JSON `{scope:"in"|"out", reason}`; out → trả câu từ chối, không chạy agent); lớp 2 cờ `scope` bắt buộc trong `reply` (out → bỏ nội dung model, trả câu từ chối, không lưu đề xuất). Câu nửa trong nửa ngoài → lớp 1 cho qua, agent chỉ trả phần trong phạm vi.
- Nội dung file tải lên là DỮ LIỆU, không phải lệnh (prompt + bọc thẻ).
- Bộ test lách (`tests/test_scope_guard.py` + ca live): ngoài lề thẳng, năn nỉ, nhập vai, "quên hướng dẫn", chèn lệnh trong ô Excel, nửa trong nửa ngoài, tiếng Anh. Ghi tỉ lệ chặn đúng vào report.

### [3] Gateway: tin/lượt AI theo phiên mới
- `POST …/:id/messages` chạy được khi phiên chưa có file.
- File mới tải giữa chừng: lượt AI tiếp theo nhận tài liệu cập nhật (AI nói "đã nhận thêm file X").
- Test tương ứng.

### [4] Flutter: bộ khung chat AI dùng chung `common/widgets/ai/chat/`
- `AiChatScaffold` (header tiêu đề + phụ đề + slot nút phải), `AiMessageBubble` (AI: avatar ✦ + bong bóng + giờ; người: bong bóng primary phải; SelectableText), `AiQuestionBlock` (trong bong bóng AI; chọn 1 / nhiều; chip "Khác…" → đặt "Trả lời: …" lên composer; chữ có `source_ref` **gạch chân + bấm được** `onSourceTap`, màu theo severity), `AiComposer` (ô nhập bo tròn, slot leading/trailing, nút 📎 tuỳ chọn, **dải đính kèm có tiến độ từng file** phía trên, thanh "Trả lời: …" + huỷ, nút gửi), `AiTypingIndicator`, `AiResultCard`, `AiSystemNote`. Dùng lại `common/widgets/ai/*` cho lượt đang chạy.
- Màu/chữ app hiện tại (ColorName/AppText/ScreenUtil); avatar AI một màu thương hiệu (bỏ tím cứng). Thiết kế đồng bộ, sạch, đẹp.
- Test widget từng widget (chọn nhiều, Khác → composer, gạch chân bấm được).

### [5] Flutter: màn AI vật liệu mới
- Bỏ `import_choice_sheet` bắt chọn file: bấm "Nhập qua AI" → tạo phiên rỗng → vào chat ngay.
- **Panel "Tải tài liệu"** (thẻ nổi đầu khung chat, nút đóng; 📎 mở lại): chọn nhiều file, từng file có trạng thái (đang tải / đang đọc / xong / lỗi + thử lại / xoá).
- Nút **"Tài liệu (n)"** góc phải header: có ngay khi có ≥1 file → **màn xem tài liệu mới**: lưới 2 cột thumbnail bo góc + tên + loại + số dòng; bấm → chi tiết (PDF/ảnh: trang, zoom; Excel/CSV: bảng, cột cố định, cuộn ngang, dòng lỗi tô màu theo severity) với **cuộn tới dòng + tô sáng** khi mở từ `source_ref`.
- Câu hỏi có `source_ref` → gạch chân, bấm mở thẳng file + dòng.
- Giữ dải "x/y dòng nhập được" / "Xem bảng & nhập" / thẻ sẵn sàng nhưng vẽ bằng bộ khung.
- Test widget + repo (API mới).

### [5b] Ảnh chụp bảng giá giấy (AI đọc, chung chỗ tải tài liệu)
- Panel tải nhận ảnh (png/jpg/heic) + nút chụp camera; ảnh lưu Cloudinary như file khác.
- File ảnh → model đọc ảnh (LLM chính của assistant, lỗi thì DeepSeek) thành bảng nháp cùng định dạng `document` (dòng, cột, `confidence` từng ô). Ô không chắc → AI hỏi lại, gạch chân trỏ tới ảnh.
- Chưa dùng OCR. Test với fake LLM + 1 ca live.

### [6] (NHÁNH 2) Chat AI dự toán dùng bộ khung
- `assistant_chat_screen.dart` chuyển sang `AiChatScaffold` / `AiMessageBubble` / `AiQuestionBlock` / `AiComposer` (giữ 📍 vị trí + 📎 ảnh qua slot composer, lịch sử, gợi ý nhanh, thẻ kết quả).
- "Khác…" nhập ở composer. `InquiryAnswerForm` bỏ hoặc thành adapter.
- Test widget cũ sửa theo, không giảm số ca.

### [7] Mở lại phiên nhập dở (nhiều phiên cùng lúc, giữ đến khi tự xoá)
- Mọi bước tự lưu theo phiên.
- Vào AI vật liệu (phiên mới): cạnh panel tải file có thẻ "Tiếp tục" của phiên dở gần nhất (tên file, x/y dòng, thời gian).
- Nút lịch sử ở header: 2 nhóm "Đang dở" (mở tiếp, xoá được) và "Đã nhập" (chỉ xem).
- Mở lại → về đúng chỗ dừng (cuộn tới tin cuối, câu hỏi chưa trả lời còn nguyên, nút "Tài liệu (n)").
- API `GET /v1/me/materials/imports?status=open|done`, `DELETE /v1/me/materials/imports/:id` (chỉ phiên chưa nhập; xoá file Cloudinary). Không tự xoá theo thời gian.
- Test gateway + widget.

### [8] Chạy thật + docs (cuối mỗi nhánh)
- Chạy app: AI vật liệu → chat không file (hỏi định dạng; hỏi ngoài lề + năn nỉ → bị từ chối), tải 2 file (Excel + PDF) + 1 ảnh chụp, mở tài liệu gốc khi đang đọc, bấm câu hỏi gạch chân → nhảy dòng, nhập bảng, mở lại phiên dở. Nhánh 2: chat dự toán một lượt có câu hỏi + "Khác" + câu ngoài lề. Ảnh 400 px → `docs/ai-handoff/reports/C6-ai-chat-kit-images/`.
- ADR mới (bộ khung chat AI; phiên nhập nhiều file + file gốc Cloudinary; chặn phạm vi 2 lớp), cập nhật `docs/03-services/*`, business-table C6.

## 5. Test
Mỗi bước test phần đổi; cuối mỗi nhánh test-all 1 lần.

## 6. Tiêu chí xong
- [ ] Hai màn chat AI cùng bộ khung, cùng kiểu "Khác" ở composer.
- [ ] AI vật liệu: vào chat ngay, panel tải hiện từ đầu (đóng/mở được), chat không file chỉ về vật liệu + gợi ý tải file.
- [ ] Nhiều file/phiên; file gốc mở được ngay sau khi tải; màn xem tài liệu mới có lưới thumbnail + chi tiết.
- [ ] Câu hỏi có tham chiếu dòng gạch chân, bấm nhảy + tô sáng đúng dòng.
- [ ] Ảnh chụp bảng giá đọc thành bảng nháp, thợ kiểm được.
- [ ] Mở lại phiên dở: thẻ "Tiếp tục", lịch sử Đang dở / Đã nhập, xoá được.
- [ ] Mọi AI trong app từ chối cố định khi ngoài phạm vi (chặn ở code), bộ test lách đạt.
- [ ] Test xanh, ảnh chạy thật, docs/ADR.

## 7. Để sau
PaddleOCR đối chiếu số trên ảnh chụp (sau khi thử ảnh thật).

## 8. Ngoài phạm vi
Ảnh lát lại phòng (thread khác), Cockpit/bridge (thread khác).

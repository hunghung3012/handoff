# Kế hoạch: Nhập vật liệu qua AI — luôn có bảng, xem được file gốc

- Mã nghiệp vụ: C6 (số 13, [spec](../../01-requirements/features/c1-material-import.md), [ADR-0013](../../04-decisions/0013-ai-material-import-mapping.md))
- Nhánh: `fix/C6-ai-import-always-table` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md).

## 1. Mục tiêu (người dùng thấy gì)
hung thử `data/samples/material-import/A04-thieu-nhom-mo-ho.csv` (Import qua AI): AI trả lời 1 câu hỏi về đơn vị,
dải trên cùng hiện **"Chưa dựng được bảng"**, nút **Xem bảng** bị khoá; có lần AI xong (`ready`) mà vẫn không có bảng.
Sau việc này:
1. **Lượt nào AI cũng phải trả cách ghép cột** cho mọi bảng có vật liệu (đoán tốt nhất), câu hỏi đi kèm chứ không thay
   bảng. File không có cột nhóm thì AI tự gán nhóm cho dòng nhìn tên là chắc, hỏi các dòng còn lại.
2. Có code chặn: AI quên ghép cột → nhắc lại 1 lần; vẫn không có → không bao giờ báo `ready`. Gateway cũng chặn:
   không có dòng nào nhập được thì `ready = false`.
3. **Xem được file gốc** ngay sau khi tải lên (cả khi chưa dựng được bảng): màn "File gốc" hiện đúng các bảng đã đọc
   từ file (mỗi sheet / bảng PDF 1 tab, có số dòng R1, R2… như AI thấy). Có ở màn chat AI và màn xem trước (cả theo mẫu).
4. **Trả lời ngay dưới từng câu hỏi** trong bong bóng chat (thay dải nút trả lời nhanh lộn xộn ở đáy màn): mỗi câu hỏi
   có các lựa chọn của riêng nó + nút **"Khác…"** để gõ câu trả lời riêng ở ô nhập bên dưới; chọn xong các câu thì bấm
   **"Gửi trả lời"** một lần.

## 2. Phạm vi
Được sửa:
- `services/assistant/prompts/material_import/{workflow.md,field_rules.md,examples.md,manifest.json}`
- `services/assistant/src/assistant/import_agent.py`, `services/assistant/tests/test_import_agent.py`
- `services/gateway/src/modules/material-imports/*.ts`, `services/gateway/test/material-imports.test.ts`
- `apps/mobile/lib/src/features/catalog/{data/catalog_repository.dart,domain/material_import.dart,presentation/import/*}`,
  `apps/mobile/test/materials_manager_test.dart`
- Docs ở mục 6.

Không được sửa: `services/estimator/**` (bộ đọc file + dựng bảng giữ nguyên), migration / schema DB (cột `document`
của `material_imports` đã có, jsonb), prompt `material-advisor` (C5), mọi module gateway khác.

## 3. Hiện trạng code
| File | Đang làm gì |
|---|---|
| `services/assistant/src/assistant/import_agent.py` | `MaterialImporter.chat`: vòng gọi công cụ tới khi LLM gọi `reply`. `_finish`: AI **không** gửi `mappings` thì giữ `req.mappings` cũ (lượt đầu cũ = `[]`), `ready = bool(args["ready"])` không kiểm gì. |
| `services/assistant/src/assistant/agent.py` dòng ~119–130 | Mẫu "nhắc 1 lần" của C5 (`nudged`): thấy reply thiếu dữ liệu → thêm `ToolResult` báo lỗi rồi `continue`. Làm y cách này. |
| `services/assistant/prompts/material_import/workflow.md` | Lượt đầu: "Trả `mappings` cho mọi bảng có vật liệu" nhưng không nói **bắt buộc kể cả khi còn hỏi**; model yếu chỉ hỏi rồi thôi. `manifest.json` version `1.2.0`. |
| `services/gateway/src/modules/material-imports/material-imports.service.ts` | `create`: mode `ai` gọi `materialImportExtract` → lưu `document` (các bảng thô) rồi `aiTurn`; mode `template` **không lưu** `document`. `view()` **bỏ** `document` và `aiState` khỏi response. `aiTurn`: `ready: reply.ready` (không kiểm bảng). |
| `services/gateway/src/modules/material-imports/material-imports.routes.ts` | 5 route `/v1/me/materials/...` (template, tạo, xem, nhắn, nhập). |
| `apps/mobile/lib/src/features/catalog/presentation/import/ai_import_screen.dart` | `_TableStrip`: `total == 0` → chữ "Chưa dựng được bảng", nút **Xem bảng** `onPressed: null`. `_ReadyCard` khi `ready`. |
| `apps/mobile/lib/src/features/catalog/presentation/import/import_preview_screen.dart` | Bảng xem trước (theo mẫu + AI). |
| `apps/mobile/lib/src/features/catalog/domain/material_import.dart` | `ImportSession.fromJson` (id, mode, filename, ready, rows, errors, messages, stats, warnings…). |
| `apps/mobile/lib/src/features/catalog/data/catalog_repository.dart` dòng ~95–115 | Gọi 4 route import. |

File thử: `data/samples/material-import/A01`–`A06` (README cùng thư mục ghi AI phải làm gì).

## 4. Các bước (mỗi bước 1 commit)

### [1] Prompt `material-import` 1.3.0: lượt nào cũng có bảng
- `workflow.md`, mục "Lượt đầu", thêm quy tắc in đậm ngay đầu mục:
  **Luôn trả `mappings` cho mọi bảng có vật liệu ngay lượt đầu, kể cả khi còn điều cần hỏi. Câu hỏi đi kèm bảng,
  không thay bảng. Chưa chắc cột nào → ghép theo đoán tốt nhất rồi nói trong `message`.**
- Thêm mục "File không có cột nhóm": dòng nào tên nói rõ nhóm (vd. "Gạch 30x60" → hỏi lát hay ốp nếu không rõ;
  "Xi PCB40" → `xi-mang`; "Tấm 9mm" kèm `1220x2440` → `tam-thach-cao`) thì patch `category_id`; dòng mơ hồ thì gom
  thành 1 câu hỏi có lựa chọn (vd. "Keo: keo dán gạch hay loại khác (bỏ)?").
- Thêm quy tắc: **chỉ nhắc đơn vị / quy cách có thật trong ô của file** (trích nguyên chữ, ghi bảng + R<n>); không suy
  ra "bao / thùng" cho dòng không ghi. Cột ghi chú kiểu "Bao 25kg", "Thùng 18L" là quy cách đóng gói: ghép vào `spec`,
  và hỏi giá trong file là theo bao hay theo kg / lít (gom theo nhóm vấn đề).
- Mục "Kết thúc": `ready = true` chỉ khi `Kết quả dựng bảng` có **ít nhất 1 dòng nhập được**.
- `examples.md`: thêm 1 ví dụ ngắn đúng dạng file A04 (`Tên,Giá,Ghi chú`, 3–4 dòng): lượt đầu trả `mappings`
  (`name`, `unit_price`, `spec` = cột Ghi chú), patch nhóm cho dòng chắc, 1–2 câu hỏi gom nhóm. Đúng `reply.schema.json`.
- `manifest.json`: `"version": "1.3.0"`.

### [2] import_agent: nhắc 1 lần khi thiếu ghép cột, chặn `ready` khi không có bảng
Trong `MaterialImporter.chat`, giống `agent.py` (biến `nudged`):
- Khi gặp `reply` mà **cả** `args.get("mappings")` rỗng **và** `req.mappings` rỗng, tài liệu có ít nhất 1 bảng ≥ 2 dòng,
  chưa nhắc lần nào, không phải vòng cuối → thêm `ToolResult(final, {"error": "Thiếu mappings. Gọi lại reply, luôn kèm
  mappings cho mọi bảng có vật liệu (đoán tốt nhất), câu hỏi để trong questions."})` rồi `continue`.
- Trong `_finish`: nếu `mappings` cuối cùng rỗng → `ready = False` (dù AI báo true) và thêm vào `dropped`:
  `"Chưa ghép được cột nào nên chưa thể nhập"`.
- Doc comment có mã bước `[2]` ở chỗ sửa.

### [3] Gateway: lưu file gốc cho cả 2 cách nhập, API xem file gốc, chặn `ready`
- `create`, mode `template`: sau `materialImportParse` gọi thêm `materialImportExtract(body)` (cùng body) và lưu
  `document` như mode `ai`. Lỗi extract (`ImportFileError` → estimator 422) ở mode template thì bỏ qua (không có file gốc
  để xem, không làm hỏng luồng theo mẫu). Không đổi kết quả parse.
- Route mới `GET /v1/me/materials/imports/:id/source` (thợ chủ): trả
  `{ kind, truncated, sheets: [{ name, rows: string[][] }] }` từ `m.document`; không có `document` → `NOT_FOUND`
  "Lần nhập này không lưu file gốc". Service `source(uid, id)` dùng `own()`.
- `view()`: thêm `hasSource: Boolean(m.document)` (vẫn không trả `document` trong view: tránh gửi lại mỗi lượt chat).
- `aiTurn`: `ready: reply.ready && applied.rows.some((r) => r.ok)`.
- Test `test/material-imports.test.ts` (chạy cả `pnpm test:pg`): (a) mode ai → `hasSource` true, `/source` trả đúng bảng
  estimator giả trả; (b) mode template → cũng có `/source`; (c) thợ khác → 404; (d) assistant giả trả `ready: true`
  nhưng không dòng nào ok → `ready` false.

### [4] Flutter: màn "File gốc" + mở được khi chưa có bảng
- `catalog_repository.dart`: `Future<Result<ImportSource>> importSource(String id)`.
- `material_import.dart`: `ImportSession.hasSource` (mặc định false), class `ImportSource { kind, truncated, sheets }`,
  `ImportSheet { name, rows }`.
- Màn mới `presentation/import/import_source_screen.dart` `ImportSourceScreen`:
  - AppBar "File gốc" + tên file; `TabBar` mỗi sheet / bảng 1 tab (1 bảng thì không cần TabBar).
  - Bảng cuộn 2 chiều (dọc + ngang), cột đầu là số dòng `R1`, `R2`… (đúng số AI dùng), hàng tiêu đề cột `A, B, C…`;
    ô dài cắt 1–2 dòng, chạm ô hiện đủ nội dung (tooltip hoặc hộp nhỏ). Có `truncated` → băng vàng "File dài, chỉ đọc
    300 dòng / 10 trang đầu". Dòng trống (mọi ô rỗng) đã được bỏ khi đọc, không cần xử lý.
  - Tải bằng `importSource`, có skeleton khi tải, lỗi thì hiện thông báo + Thử lại.
- `ai_import_screen.dart` `_TableStrip`: khi `total == 0` hiện chữ "Chưa dựng được bảng" + nút **"Xem file gốc"**
  (bật nếu `hasSource`), không khoá. Khi có bảng: giữ nút "Xem bảng", thêm icon nút `Icons.description_outlined`
  tooltip "File gốc".
- `import_preview_screen.dart`: AppBar thêm action "File gốc" (khi `session.hasSource`), dùng cho cả theo mẫu.
- Test `test/materials_manager_test.dart`: (a) phiên AI `rows` rỗng + `hasSource` → bấm "Xem file gốc" mở màn, thấy ô
  dữ liệu và nhãn `R2`; (b) phiên có bảng → nút File gốc ở màn xem trước mở được.
- `flutter analyze` sạch.

### [5] Flutter: trả lời ngay dưới từng câu hỏi, nút "Khác…"
Chỉ sửa `ai_import_screen.dart` (+ widget tách file mới trong `presentation/import/` nếu dài) và test.
- **Bỏ** `_QuickReplies` (dải chip ở đáy màn, gộp lựa chọn của mọi câu hỏi).
- Trong `_Bubble` của **tin AI mới nhất** (chưa có tin người dùng sau nó): dưới mỗi câu hỏi hiện các lựa chọn của chính
  câu đó dạng `ChoiceChip` (chọn 1; bấm lại chip đang chọn = bỏ chọn) + chip cuối **"Khác…"** (icon bút).
  - Bấm "Khác…": ô nhập ở đáy được focus, phía trên ô nhập hiện nhãn nhỏ `Trả lời: <câu hỏi>` có nút ×. Chữ gõ trong
    ô lúc đó là câu trả lời của câu hỏi đó (chip "Khác…" hiện nội dung đã gõ, cắt ngắn, khi người dùng bấm Enter/nút
    "Xong" cạnh nhãn); × = huỷ chế độ trả lời câu đó, ô nhập về gõ tự do như cũ.
  - Câu đã có trả lời: dấu ✓ cạnh câu hỏi.
- Dưới cùng bong bóng (khi có ≥ 1 câu đã trả lời): nút **"Gửi trả lời (đã trả lời x/y)"**. Gửi 1 tin duy nhất, mỗi câu
  1 dòng: `<câu hỏi> → <trả lời>`; câu chưa trả lời thì không gửi dòng đó. Chỉ 1 câu hỏi thì vẫn gửi dạng
  `<câu hỏi> → <trả lời>` (AI biết đang trả lời câu nào). Gửi xong xoá các lựa chọn tạm.
- Tin AI cũ hơn: câu hỏi hiện như hiện nay (không chip, không bấm được).
- Ô nhập tự do vẫn gửi được bình thường bất cứ lúc nào (không bắt buộc trả lời câu hỏi).
- Trạng thái chọn chỉ giữ trong màn (không lưu server, không đổi API).
- Test `test/materials_manager_test.dart`: tin AI 2 câu hỏi → chọn chip câu 1, bấm "Khác…" câu 2 gõ "theo bao 25kg",
  bấm Gửi trả lời → repo nhận đúng 1 tin 2 dòng `Câu1 → lựa chọn` và `Câu2 → theo bao 25kg`; tin AI cũ không có chip.

### [6] Docs
- `docs/01-requirements/features/c1-material-import.md`: thêm "File gốc" và cách trả lời dưới từng câu hỏi vào mục Màn hình + route `/source` vào mục API;
  ghi prompt `material-import` 1.3.0.
- `docs/03-services/assistant.md`: dòng prompt `material_import/` ghi version 1.3.0 + quy tắc "lượt nào cũng có mappings,
  nhắc 1 lần, không có mappings thì không ready".
- `packages/api-contracts/openapi.yaml`: thêm `GET /v1/me/materials/imports/{id}/source`; response tạo / xem có `hasSource`.

## 5. Test bắt buộc
- assistant `tests/test_import_agent.py`: (a) prompt version `1.3.0` và `workflow.md` chứa câu "Luôn trả `mappings`";
  (b) FakeProvider lượt 1 trả `reply` không mappings, lượt 2 có mappings → response có mappings, LLM được gọi 2 lần,
  lời nhắc nằm trong tin nhắn tool; (c) FakeProvider 2 lần đều không mappings → `ready` false, `dropped` có
  "Chưa ghép được cột nào"; (d) lượt sau đã có `req.mappings` cũ, AI không gửi mappings → **không** nhắc (giữ mappings cũ).
- gateway + Flutter như bước [3], [4], [5]. Cuối cùng `scripts/test-all.ps1` xanh.

## 6. Docs
Như bước [6].

## 7. Tiêu chí xong
- [ ] Prompt 1.3.0; lượt đầu thiếu mappings → nhắc đúng 1 lần (test chứng minh).
- [ ] Không có mappings / không dòng nào nhập được → `ready` luôn false (assistant + gateway, test chứng minh).
- [ ] `GET …/imports/:id/source` cho cả 2 cách nhập; người khác 404.
- [ ] Chat AI: chưa có bảng vẫn bấm được "Xem file gốc"; màn xem trước có "File gốc".
- [ ] Lựa chọn nằm ngay dưới từng câu hỏi, có "Khác…" gõ ở ô dưới, "Gửi trả lời" gửi 1 tin `câu → trả lời` mỗi dòng.
- [ ] Báo cáo ghi kết quả chạy thật với Gemini cho **A04** và **A01** (nếu có key trong máy): lượt đầu có bảng chưa,
      AI hỏi gì, mấy dòng nhập được. Không có key thì ghi "chưa chạy thật".
- [ ] `test-all.ps1` xanh, `flutter analyze` + `pnpm typecheck` sạch; diff chỉ có file ở mục 2.

## 8. Ngoài phạm vi
- Sửa bộ đọc file / dựng bảng ở estimator, OCR PDF scan.
- Tô màu cột đã ghép trên màn File gốc (có thể làm sau: cần trả `aiState.mappings` ra app).
- Đổi luồng nhập theo mẫu (ngoài việc lưu file gốc để xem).

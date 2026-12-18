# Kế hoạch: Chat AI vật liệu hỏi kỹ trước khi gợi ý, nêu thông tin + tình trạng phòng, chọn nhiều đáp án

- Mã nghiệp vụ: C5 · Nhánh: `feature/C5-ask-thoroughly` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md): mỗi bước `[1]`…`[6]` là 1 commit, đánh dấu mã bước trong code,
  push nhánh, **không merge**, viết `reports/C5-assistant-ask-thoroughly.md`.
- **Phạm vi được sửa**: `services/assistant/**` (prompt + agent + test), `services/gateway/src/modules/assistant/**`
  + test assistant của gateway, `apps/mobile/lib/src/features/assistant/**` + test, docs ở bước [6].
  **Không** đổi DB / migration, không đổi luật tiền (LLM vẫn không ra số tiền), không đổi model / nhà cung cấp LLM.

## 1. Lỗi hiện tại (hung báo 18/12/2026, có ảnh)

Thợ nhắn "xin chào" ở Chat AI của phòng ngủ (A). AI hỏi 2 câu (Phân khúc: Tiết kiệm / Trung bình / Cao cấp;
Phong cách: Hiện đại / Vân gỗ / Tối giản). Thợ **bấm 1 chip** → app gửi ngay chip đó thành 1 tin → AI coi là đủ và
**gợi ý luôn danh sách vật liệu**. Vấn đề:
1. Chip trả lời nhanh gửi ngay khi bấm 1 cái, không chọn được nhiều, không trả lời được cả 2 câu cùng lúc.
2. Prompt chỉ đòi tối thiểu (phạm vi, phân khúc, phong cách…), "thiếu thì hỏi", nên AI hỏi ít và gợi ý sớm.
3. AI không nói ra thông tin phòng (kích thước, diện tích) và tình trạng tường dù gateway **đã gửi** trong bối cảnh.

## 2. Mục tiêu (người dùng thấy gì)

- Tin đầu tiên của AI luôn mở bằng **tóm tắt phòng**: tên + loại phòng, kích thước D×R×C và diện tích sàn / tường /
  trần nếu đã đo (chưa đo thì ghi "chưa có số đo"), **tình trạng tường đã xác nhận** nếu có (tên lỗi, số ảnh), chưa
  có thì ghi "chưa khảo sát / chưa xác nhận tình trạng tường".
- AI **hỏi kỹ theo 2–3 lượt**, mỗi lượt tối đa 4 câu, mỗi câu 3–6 lựa chọn; câu nào hợp chọn nhiều thì cho chọn nhiều.
- Trước khi gợi ý, AI **tóm tắt yêu cầu** đã chốt và hỏi "Đúng chưa?" (Đúng, gợi ý đi / Sửa lại). Chỉ gợi ý sau khi thợ
  đồng ý, hoặc khi thợ nói rõ "gợi ý luôn".
- Trên app: chip là **chọn / bỏ chọn** (câu `multi` chọn nhiều, câu thường chọn 1), có chip **"Khác…"** để gõ thêm,
  và 1 nút **"Gửi trả lời"** gửi gộp mọi câu 1 lần. Gõ tự do ở ô chat vẫn được như cũ.

## 3. Hiện trạng code

| File | Đang làm gì |
|---|---|
| `services/assistant/prompts/manifest.json` | Bộ prompt `material-advisor` **1.4.0**, ghép `system.md, workflow.md, catalog_rules.md, glossary.md, examples.md`; modes; `reply.schema.json`. |
| `services/assistant/prompts/system.md` | Luật 4: "Hỏi trước khi gợi ý nếu thiếu thông tin quan trọng… tối đa 3 câu, 2–5 lựa chọn". |
| `services/assistant/prompts/workflow.md` | Giai đoạn `gather` → `propose` → `review` → `offer_image` → `done`; mục "Tình trạng khu vực (nếu có `condition`)". |
| `services/assistant/prompts/modes/requirements.md` | "nói chung chung thì hỏi phạm vi + phân khúc + phong cách". |
| `services/assistant/prompts/examples.md` | Ví dụ 1 (hỏi) → Ví dụ 2 (đủ là gợi ý ngay). |
| `services/assistant/prompts/reply.schema.json` | `questions[]`: `{id, text, options}` (≤ 3 câu, 2–5 lựa chọn). |
| `services/assistant/src/assistant/models.py` | `Question(id, text, options)`; `RoomCtx` có `kind, floor_m2, wall_m2, ceiling_m2, length_m, width_m, height_m, condition` (`RoomConditionCtx.defects[]`). |
| `services/assistant/src/assistant/agent.py` | `_finish()`: cắt `questions[:3]`, `options[:5]`. `_context_block()` đưa `project` (gồm rooms + condition) vào tin người dùng. |
| `services/gateway/src/modules/assistant/assistant.service.ts` | Dựng context (rooms + diện tích + `conditionForAI`), dòng ~30 kiểu `questions: {id,text,options}[]`, dòng ~228 đẩy `{type:'inquiry', questions}` vào tin. |
| `apps/mobile/lib/src/features/assistant/domain/assistant.dart` | `Question(id, text, options)`, `InquiryContent`. |
| `apps/mobile/lib/src/features/assistant/presentation/widgets/chat_widgets.dart` | `_MessageBubble`: với câu hỏi ở tin mới nhất (`active`), `Wrap` các `_AnswerChip(onTap: () => onAnswer(o))` → **gửi ngay**. `_AnswerChip` dòng ~321. |
| `apps/mobile/lib/src/features/assistant/presentation/assistant_chat_screen.dart` | `onAnswer: (t) => _send(text: t)` (dòng ~318). |

## 4. Các bước (mỗi bước 1 commit)

### [1] Prompt 1.5.0 (`services/assistant/prompts/`)
- `manifest.json`: `version` → `1.5.0`.
- `system.md` luật 4 đổi thành: **Hỏi kỹ trước khi gợi ý.** Mỗi lượt hỏi tối đa 4 câu, mỗi câu 3–6 lựa chọn ngắn.
  Câu cho phép chọn nhiều (phong cách, tông màu, ưu tiên, bề mặt cần làm) đặt `multi: true`. Không gợi ý vật liệu
  khi chưa qua bước "tóm tắt yêu cầu" (workflow) trừ khi người dùng nói rõ muốn gợi ý ngay.
- `workflow.md`, mục `gather` viết lại:
  1. **Tin đầu tiên của cuộc trò chuyện** (lịch sử chưa có tin trợ lý): `message` mở bằng tóm tắt từng khu vực trong
     phạm vi: tên, loại (`kind`), `D×R×C m` và `sàn / tường / trần m²` nếu có, không có ghi "chưa có số đo"; tình trạng
     tường từ `condition` (tên lỗi + số ảnh), không có `condition` ghi "chưa có tình trạng tường đã xác nhận".
     Không bịa số, không làm tròn khác bối cảnh.
  2. **Danh sách cần biết** (hỏi dần, 2–3 lượt, câu đã có trong bối cảnh / đã trả lời thì không hỏi lại):
     bề mặt + việc cần làm (sàn / tường / trần; lát, ốp, sơn, thạch cao — `multi`), phân khúc, phong cách (`multi`),
     tông màu (`multi`), độ bóng / bề mặt (bóng, mờ, nhám) nếu có gạch / sơn, kích thước gạch ưu tiên nếu có lát / ốp,
     điều kiện sử dụng (khu ướt, trẻ nhỏ, người già, thú cưng — `multi`), hãng ưu tiên hoặc tránh (có lựa chọn
     "Không quan trọng"), và **cách xử lý hiện trạng** nếu `condition` có lỗi (vd. "Bả + sơn lại", "Trát lại rồi sơn",
     "Để tôi tự xử lý"), chỉ dùng công việc có trong `works` như mục Tình trạng khu vực đã ghi.
  3. Người dùng chỉ trả lời một phần (có "(chưa trả lời)") → hỏi lại phần còn thiếu, không tự đoán.
  4. **Tóm tắt yêu cầu**: khi đủ danh sách, `message` liệt kê ngắn các yêu cầu đã chốt theo từng khu vực, kèm đúng 1
     câu hỏi `{"id":"confirm_brief","text":"Yêu cầu như trên đúng chưa?","options":["Đúng, gợi ý đi","Sửa lại"]}`,
     `stage` vẫn `gather`. Chỉ khi người dùng chọn "Đúng, gợi ý đi" (hoặc nói muốn gợi ý ngay) mới sang `propose`.
- `modes/requirements.md`: bỏ câu "hỏi phạm vi + phân khúc + phong cách trước", thay bằng "làm đủ mục `gather` của
  workflow (tóm tắt phòng → hỏi kỹ → tóm tắt yêu cầu → gợi ý)".
- `reply.schema.json`: `questions.description` → "tối đa 4", mỗi item thêm
  `"multi": {"type": "boolean", "description": "true: cho chọn nhiều lựa chọn"}`; `options` mô tả "3–6 lựa chọn".
- `examples.md`: sửa Ví dụ 1 thành tin đầu tiên có tóm tắt phòng (vd. "Phòng ngủ A (phòng ngủ): 3,6×3,2×2,8 m, sàn
  11,5 m², tường 31,2 m². Tình trạng tường: Ẩm thấm (2 ảnh), Nứt nhỏ (1 ảnh).") + 4 câu hỏi có `multi`; thêm ví dụ
  "trả lời một phần → hỏi tiếp phần thiếu"; Ví dụ 2 thêm bước tóm tắt yêu cầu + `confirm_brief` trước khi gợi ý.
  Số liệu trong ví dụ là minh hoạ, ghi rõ "minh hoạ".

### [2] Agent nhận `multi`, nới giới hạn (`services/assistant/src/assistant/`)
- `models.py`: `Question` thêm `multi: bool = False`.
- `agent.py` `_finish()`: `questions[:4]`, `options[:6]`, đọc `multi=bool(q.get("multi"))`.
- Test `tests/test_agent.py`: (a) LLM giả trả 5 câu, 1 câu 7 lựa chọn, 1 câu `multi: true` → nhận 4 câu, ≤ 6 lựa chọn,
  `multi` giữ đúng; (b) `prompt_version` = `material-advisor/1.5.0` (xem cách test cũ so `LIB.version`);
  (c) system prompt ghép có chuỗi "confirm_brief" và "chưa có số đo" (đảm bảo prompt mới được nạp).

### [3] Gateway chuyển `multi` (`services/gateway/src/modules/assistant/`)
- Kiểu `questions` (dòng ~30) thêm `multi?: boolean`; khi đẩy `inquiry` giữ nguyên `multi` (chỉ gửi khi `true`).
- Mở `src/clients/python.ts` kiểm hàm chat assistant không lọc mất trường lạ; nếu có schema / map thì thêm `multi`.
- Test trong `test/assistant.test.ts` (theo mẫu test sẵn có, python giả): assistant trả câu có `multi: true` → tin
  `inquiry` của gateway có `multi: true`; câu không có `multi` → không có trường đó.

### [4] App: chọn nhiều + "Khác…" + "Gửi trả lời" (`apps/mobile/lib/src/features/assistant/`)
- `domain/assistant.dart`: `Question` thêm `final bool multi` (mặc định false), đọc `q['multi'] == true`.
- `presentation/widgets/chat_widgets.dart`: thay khối chip trả lời của `InquiryContent` bằng widget mới
  `InquiryAnswerForm` (file mới `presentation/widgets/inquiry_answer_form.dart`, StatefulWidget):
  - Chỉ hiện khi tin là mới nhất và không `busy` (giữ logic `active` hiện có). Tin cũ: hiện câu hỏi, không chip.
  - Mỗi câu: chip chọn / bỏ chọn (`Key('answer-<qid>-<option>')` giữ như cũ). `multi: false` → chọn chip khác thì bỏ
    chip cũ; `multi: true` → bật / tắt từng chip. Chip đang chọn: nền `ColorName.primary`, chữ trắng.
  - Thêm chip **"Khác…"** (`Key('answer-<qid>-other')`): bấm mở ô nhập 1 dòng ngay dưới câu đó; chữ gõ coi như 1 lựa chọn.
  - Câu `id == 'confirm_brief'` (và câu `image` đang có): **giữ hành vi cũ**, bấm là gửi ngay (không cần nút).
  - Nút **"Gửi trả lời"** (`Key('answer-submit')`) dưới cùng, bật khi có ≥ 1 câu đã chọn. Gửi **1 tin** dạng text:
    mỗi câu 1 dòng `"<text câu hỏi> <các lựa chọn, cách nhau ", ">"`, câu chưa chọn ghi `"<text câu hỏi> (chưa trả lời)"`.
    Gọi qua `onAnswer(text)` sẵn có (không đổi `_send`).
- Không đổi `assistant_chat_screen.dart` trừ khi cần truyền thêm cờ; nếu đổi thì nêu trong commit.
- Test widget `test/assistant_test.dart` (theo mẫu có sẵn với FakeApi): tin `inquiry` 2 câu (1 `multi`) → bấm 2 chip ở
  câu `multi` + 1 chip ở câu thường + chọn lại chip khác ở câu thường → bấm "Gửi trả lời" → tin gửi đi đúng chuỗi 2 dòng,
  câu thường chỉ còn chip chọn sau; chưa chọn gì thì nút tắt; chỉ chọn 1 câu → câu kia có "(chưa trả lời)";
  "Khác…" gõ "vân đá xám" → có trong chuỗi; câu `confirm_brief` bấm là gửi ngay.

### [5] Thử thật với LLM (không commit key, không bắt buộc xanh CI)
- Nếu máy có `GEMINI_API_KEY` (trong `.secrets/local.env`): chạy test live sẵn có (`tests/test_live.py`, xem cách bật
  trong file) hoặc chạy app, mở Chat AI 1 phòng có số đo + tình trạng đã xác nhận, nhắn "xin chào". Ghi vào report:
  tin đầu có tóm tắt phòng + tình trạng không, AI hỏi mấy lượt, có `confirm_brief` trước khi gợi ý không.
  Không có key thì ghi "chưa thử live" trong report, bỏ qua bước này (không commit).

### [6] Docs
- `docs/03-services/assistant.md`: prompt 1.5.0, quy tắc gather mới (tóm tắt phòng, danh sách cần biết, `confirm_brief`),
  `Question.multi`, giới hạn 4 câu / 6 lựa chọn.
- `docs/03-services/mobile.md` (mục trợ lý / chat): chip chọn nhiều, "Khác…", "Gửi trả lời", câu gửi ngay.
- `packages/api-contracts/openapi.yaml` dòng ~695: ghi `inquiry.questions[].multi`.
- `docs/01-requirements/business-table.md` dòng **C5**: thêm "hỏi kỹ + tóm tắt yêu cầu trước khi gợi ý (prompt 1.5.0)".

## 5. Test bắt buộc
Đã ghi trong [2], [3], [4]. Thêm: `scripts/test-all.ps1` xanh (máy không có `uv` trong PATH thì chạy `pytest` bằng
`.venv` của từng service như lần trước và ghi rõ trong report).

## 6. Tiêu chí xong (người review kiểm từng dòng)
- [ ] `material-advisor` = 1.5.0; `prompt_version` trả về đúng.
- [ ] Prompt: tin đầu có tóm tắt phòng (số đo / "chưa có số đo") + tình trạng tường (hoặc "chưa có…"); danh sách cần
      biết; hỏi lại phần "(chưa trả lời)"; `confirm_brief` trước khi gợi ý.
- [ ] `multi` đi suốt assistant → gateway → app.
- [ ] App: bấm chip không gửi ngay (trừ `confirm_brief`, `image`); chọn nhiều đúng; "Khác…"; "Gửi trả lời" gửi 1 tin gộp.
- [ ] Không có số tiền do LLM tự ra; không đổi DB.
- [ ] Test mới ở [2], [3], [4] có và xanh; test-all xanh; `flutter analyze`, `pnpm typecheck` sạch.
- [ ] Report có kết quả thử live (hoặc ghi chưa thử).

## 7. Ngoài phạm vi
- Đổi giao diện thẻ kết quả vật liệu, tạo ảnh, áp vào dự toán.
- Thêm stage mới vào máy trạng thái hội thoại (giữ `gather / review / offer_image / done`).
- Đổi prompt nhập vật liệu (`prompts/material_import/`).

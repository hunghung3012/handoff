# Báo cáo: Chat AI vật liệu hỏi kỹ trước khi gợi ý, nêu thông tin + tình trạng phòng, chọn nhiều đáp án
Nhánh: `feature/C5-ask-thoroughly` (đã push, chưa merge) · Base: `29cd942`

## Commit theo bước
- [1] `6ce9f3b` `feat(C5): [1] prompt material-advisor 1.5.0 hỏi kỹ, tóm tắt phòng, confirm_brief`
- [2] `849bcdc` `feat(C5): [2] agent nhận multi, nới tối đa 4 câu / 6 lựa chọn`
- [3] `e65f628` `feat(C5): [3] gateway chuyển tiếp cờ multi của inquiry`
- [4] `97b990c` `feat(C5): [4] chọn nhiều chip, Khác…, Gửi trả lời và test widget`
- [5] (Thử live với `GEMINI_API_KEY` trong `services/assistant/.env`, không commit)
- [6] `4341811` `docs(C5): [6] cập nhật assistant.md, mobile.md, openapi.yaml, bảng nghiệp vụ`

## Test
- `scripts/test-all.ps1`: `gateway` xanh (141 passed, 1 skipped), `gateway (postgres)` xanh (142 passed), `mobile` xanh (108 passed), `flutter analyze` sạch, `pnpm typecheck` sạch. Phần gọi `uv` cho Python không chạy được vì môi trường shell không có `uv` trên PATH.
- Chạy trực tiếp `.venv\Scripts\pytest.exe -q` ở 3 service Python: `estimator` 82 passed, `vision` 36 passed, `assistant` 17 passed (1 deselected `-m live`).
- Tổng: 385 test xanh (142 gateway Postgres + 108 mobile + 82 estimator + 36 vision + 17 assistant).

## Thử live với LLM ([5])
- Đã gọi thử 2 lượt trực tiếp qua `MaterialAdvisor` + `GeminiProvider` (`gemini:gemini-3.5-flash-lite`, prompt `material-advisor/1.5.0`) + `FakeCatalog`, phòng `Phòng ngủ A` có số đo (`3,6×3,2×2,8 m`, sàn `11,52 m²`, tường `31,20 m²`) và tình trạng tường đã xác nhận (`Ẩm thấm` 2 ảnh, `Nứt nhỏ` 1 ảnh), tin mở đầu `"xin chào"`:
  - **Lượt 1**: tin trả về mở đầu bằng đúng tóm tắt phòng + số đo + tình trạng tường đã xác nhận; đặt 4 câu hỏi (`scope` `multi: true`, `budget` `multi: false`, `style` `multi: true`, `condition_fix` `multi: false`), chưa gợi ý vật liệu.
  - **Lượt 2** (trả lời các câu trên): tóm tắt lại yêu cầu đã chốt và gửi đúng 1 câu `confirm_brief` (`"Yêu cầu như trên đúng chưa?"` với `['Đúng, gợi ý đi', 'Sửa lại']`) trước khi chuyển sang gợi ý.

## Tiêu chí xong
- [x] `material-advisor` = 1.5.0; `prompt_version` trả về đúng.
- [x] Prompt: tin đầu có tóm tắt phòng (số đo / "chưa có số đo") + tình trạng tường (hoặc "chưa có…"); danh sách cần biết; hỏi lại phần "(chưa trả lời)"; `confirm_brief` trước khi gợi ý.
- [x] `multi` đi suốt assistant → gateway → app.
- [x] App: bấm chip không gửi ngay (trừ `confirm_brief`, `image`); chọn nhiều đúng; "Khác…"; "Gửi trả lời" gửi 1 tin gộp.
- [x] Không có số tiền do LLM tự ra; không đổi DB.
- [x] Test mới ở [2], [3], [4] có và xanh; toàn bộ suite xanh; `flutter analyze`, `pnpm typecheck` sạch.
- [x] Report có kết quả thử live.

## Lệch kế hoạch
- `[4]` `assistant_chat_screen.dart` thêm 1 dòng `import 'widgets/inquiry_answer_form.dart';` vì `chat_widgets.dart` là file `part` (không chứa được `import` riêng).
- `[5]` Chạy thử live bằng script inline qua `MaterialAdvisor` + `GeminiProvider` + `FakeCatalog` thay vì bật `estimator` cho `tests/test_live.py`.

## Câu hỏi còn mở
- Không.

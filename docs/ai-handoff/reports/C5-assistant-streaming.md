# Báo cáo: Trợ lý AI trả lời dần (streaming) + khung chờ cho bảng
Nhánh: `feat/C5-assistant-streaming` (đã push, chưa merge) · Base: `ad5cc8b`

## Ai làm phần nào
- **AI trước** (hết token giữa chừng): viết dở bước [1] (`llm/base.py`, `llm/openai_compat.py`, file test bị chép đôi),
  chưa commit gì.
- **Claude (phiên này)**: rà và sửa phần [1] dở dang (đứt mạng giữa chừng không thử lại với mọi lỗi httpx, ráp
  `tool_calls` theo index, lấy `finish_reason`, viết lại test), commit [plan], [1]–[8], test-all, chạy thật DeepSeek
  400 px, viết report.
- **ChatGPT/Codex** (21/12, lúc Claude hết token, hung nhờ): chạy thật DeepSeek 1400 px và Haiku 400 px (2 lần), chụp
  12 ảnh, chạy lại test-all; không sửa code. Phát hiện lỗi Haiku hiện JSON (mục "Câu hỏi còn mở").

## Commit theo bước
- [plan] `e4a2cd3` docs(C5): [plan] kế hoạch trả lời dần (streaming)
- [1] `236ebdf` feat(C5): [1] provider sinh có luồng sự kiện (generate_stream)
- [1] `a305d6a` refactor(C5): [1] (sửa) import Callable từ collections.abc (ruff)
- [2] `b1cf1e2` feat(C5): [2] đọc JSON dở dang của reply (ReplyWatcher)
- [3] `ef93ede` feat(C5): [3] agent phát sự kiện tiến trình + POST /chat/stream (NDJSON)
- [4] `bc84b23` feat(C5): [4] gateway đọc NDJSON assistant, đẩy tiến trình xuống app qua WebSocket
- [5] `b3c983b` feat(C5): [5] widget AI dùng chung
- [5] `285a46d` fix(C5): [5] (sửa) tiêu đề khung suy nghĩ không tràn hàng; AiPendingSwitcher xếp con theo khung cha
- [6] `ad28e90` feat(C5): [6] màn chat trợ lý hiện lượt AI chạy dần qua WebSocket
- [7] `27f586e` docs(C5): [7] ADR-0017; docs assistant / gateway / mobile
- [8] `a9bfc82` feat(C5): [8] nhập vật liệu qua AI (C6) dùng lại hạ tầng trả lời dần
- [3] `77fa016` fix(C5): [3] (sửa) không stream chữ thường của model, chỉ lời nhắn của reply → `78dea25` bỏ lại
  (hung 22/12 "haiku ko cần fix") → `344e262` bật lại (hung cho toàn quyền làm xong; lỗi không riêng Haiku, DeepSeek dự
  phòng cũng có thể dính).
- [3] `88fee07` fix(C5): [3] (sửa) bước "Đang đọc yêu cầu" xong ngay khi model bắt đầu trả lời
- [5] `3186aae` fix(C5): [5] (sửa) chữ đang chạy dùng cùng kiểu chữ với tin AI thật (Roboto w400)

## Test
`scripts/test-all.ps1` tại `a9bfc82` → **Tất cả test xanh** (Claude chạy 20/12, ChatGPT chạy lại 21/12, cùng số):
estimator 109 · vision 36 · assistant 138 (1 deselected live) · gateway typecheck sạch + 166 (1 skipped) ·
gateway Postgres 167 · mobile `flutter analyze` sạch + 146. Sau các commit (sửa) 22/12: assistant 139 xanh + ruff sạch, `flutter test` 2 file streaming xanh, rồi test-all lần cuối trước khi merge.

Test mới: `services/assistant/tests/test_openai_compat_stream.py` (SSE: chữ, suy nghĩ, tham số chia mảnh / về 1 cục,
usage, nhắc 1 lần, thử lại trước byte đầu, đứt giữa chừng, Completion giống bản không stream),
`tests/test_partial_json.py` (cắt JSON ở mọi vị trí, `\"`, `\n`, tiếng Việt, emoji, `items` trước `message`),
`tests/test_stream.py` (thứ tự sự kiện, final = `/chat`, lỗi → 1 `error`, nhập vật liệu);
`services/gateway/test/assistant-stream.test.ts` (NDJSON cắt giữa ký tự UTF-8, error → AppError, gom 100 ms, thợ nhận
/ khách không, lỗi giữa chừng vẫn `assistant.done`, dữ liệu lưu giống luồng cũ, scope import);
`apps/mobile/test/ai_widgets_test.dart` (360 / 1400 px), `test/assistant_stream_test.dart` (controller, màn chat,
màn nhập vật liệu).

## Chạy thật
Stack của nhánh chạy ở cổng riêng (assistant 8013, gateway 8090, Flutter web 5180, estimator dùng chung 8001), dự án
"Phong 2" (1 khu vực, có số đo), yêu cầu mẫu của kế hoạch. Ảnh ở `C5-assistant-streaming-images/`.

| Lượt | Ảnh | Kết quả |
|---|---|---|
| DeepSeek 400 px (Claude) | `deepseek-400-running-6s/15s/30s`, `-done` | ~59 s, 97 sự kiện WS. Thấy bước "Đang đọc yêu cầu", khung "Đang suy nghĩ…" chạy chữ, xong ra câu hỏi lựa chọn. |
| DeepSeek 1400 px (ChatGPT) | `deepseek-1400-running-status/text/pending`, `-done` | 14 s, 10 sự kiện; lời nhắn chạy dần + khung xương câu hỏi lựa chọn rồi câu hỏi thật. Lượt này không có suy nghĩ. |
| Haiku 400 px (ChatGPT, 2 lần) | `haiku-400-*`, `haiku-retry-400-*` | Lần 1 hiện JSON thô lúc chờ, rồi lỗi "quá 8 vòng" (`haiku-400-limit`). Lần 2 có khung xương bảng, xong thì lời nhắn chép lại câu hỏi kèm `multi`/`options`. |
| Haiku 1400 px | — | Không chạy: hung bỏ Haiku (22/12). |

Dự án chỉ có 1 khu vực nên DeepSeek hỏi lại thay vì ra danh sách vật liệu: **chưa thấy tận mắt** khung xương bảng vật
liệu → bảng thật trên app thật với DeepSeek (có test widget + ảnh Haiku lần 2), chưa chạy tay luồng nhập vật liệu C6.

## Tiêu chí xong
- [x] Trong lúc chờ thấy các bước nối dần; DeepSeek có khung "Đang suy nghĩ…" chạy chữ. Haiku chạy chữ từng chữ (có, nhưng lộ JSON — xem dưới).
- [~] Bảng vật liệu / câu hỏi / bảng nhập có khung xương shimmer rồi thay bằng thật: có test + ảnh khung câu hỏi (DeepSeek) và khung bảng (Haiku); chưa thấy bảng vật liệu DeepSeek trên app thật, chưa chạy tay C6.
- [x] Mất WS / provider không stream: 3 chấm như cũ (test màn + agent với FakeProvider).
- [x] API HTTP cũ giữ hợp đồng, dữ liệu lưu không đổi (test gateway so sánh với luồng cũ).
- [x] Khách không nhận sự kiện trợ lý (test gateway).
- [~] test-all xanh, analyze sạch; ảnh: DeepSeek đủ 2 cỡ, Haiku chỉ 400 px (đã bỏ Haiku).

## Lệch kế hoạch
- [5] `AiSkeletonTable` thêm tham số `action` (khối nút) — thẻ kết quả thật của chat là thẻ tóm tắt có nút "Xem danh sách", không phải bảng; giữ chiều cao khớp.
- [6] Tin thật thay bubble tạm bằng fade 250 ms đúng chỗ, không bọc bằng `AiPendingSwitcher` — bọc AnimatedSize quanh tin có form làm cắt khung và trượt cú bấm (test cũ đỏ). Switcher vẫn dùng cho 3 chấm → bubble tạm.
- [8] `pending: import_table` phát ngay đầu lượt khi file có bảng (DeepSeek chỉ đưa tham số reply ở cuối); bước "Đang kiểm giá" phát ở gateway (estimator dựng bảng ở gateway). Lượt đầu (tải file) app chưa biết `importId` nên nhận lượt import đầu tiên rồi khoá theo id đó.

## Câu hỏi còn mở
- ~~Model viết câu trả lời vào chữ thường (`content`) thì app hiện thô~~ (thấy với Haiku, `haiku-400-running-pending.png`): **đã sửa** (`344e262`), chỉ stream lời nhắn của `reply`. Lệch kế hoạch [3] ("text thường → text") vì lý do này.
- Haiku: lặp tra catalog tới "quá 8 vòng" (có lần tra ra 0 mẫu) và chép câu hỏi kèm `multi`/`options` vào lời nhắn — chuyện prompt / model, ngoài phạm vi; luồng không stream cũng vậy.
- ~~Vòng xoay "Đang đọc yêu cầu" còn quay khi chữ đã chạy; chữ đang chạy đậm hơn tin thật~~ (ảnh 1400 px chụp trước khi sửa): **đã sửa** (`88fee07`, `3186aae`).

# Báo cáo: E7a-chat-core

Nhánh: `feature/E7a-chat-core` (Đợt 1 đã push, chưa merge) · Base: `0873187`

## Đợt 1

### Commit theo bước

- [1] `0f59176` feat(E7): [1] lưu cuộc chat và tin nhắn
- [2] `8af57ef` feat(E7): [2] lưu loại tài nguyên của tệp
- [5] `e0c1a27` refactor(E7): [5] tách giao diện chat dùng chung

### Đã làm

- Migration 0026, các bảng chat và hợp đồng Store cho memory/Postgres.
- FileStorage nhận và trả loại tài nguyên, mặc định là ảnh.
- Thành phần chat dùng chung, chuyển chat AI sang dùng thành phần chung, thêm test widget.
- Chưa làm [3], [4], [6], [7], [8] theo phân chia đợt.

### Test

- Gateway typecheck sạch. `pnpm test` đạt 148, bỏ qua 1 test chỉ dành cho Postgres.
- `pnpm test:pg` đạt 149.
- `flutter analyze` sạch. `flutter test` đạt 128, gồm test chat AI không sửa.
- `screenshots/chat_shot.dart` chạy trước và sau. Ảnh chat AI 786 × 1704 px không có pixel khác biệt.
- Lần chạy đầu `scripts/test-all.ps1` chưa xanh do lỗi kiểu dữ liệu, cảnh báo phân tích và thiếu lệnh `uv`. Đã sửa lỗi kiểu dữ liệu và cảnh báo. Chạy lại Gateway và Flutter thành công. Ba service Python chạy pytest bằng môi trường có sẵn, đạt lần lượt 109, 36, 20 test, có 1 test assistant được chọn bỏ qua. Chưa xác nhận lại chính script tổng với `uv`.

### Tiêu chí xong của kế hoạch

- [ ] Migration `0026_chats` chạy được trên DB trống và DB đang có dữ liệu (`pnpm db:migrate` 2 lần không lỗi). Đã chạy bộ test Postgres với schema tạm, chưa chạy riêng lệnh hai lần trên DB có dữ liệu.
- [ ] Thợ: chạm thẻ khách mở chat; ⋮ vẫn Sửa / Xoá; thẻ có xem trước + chấm chưa đọc; badge tab Khách hàng.
- [ ] Thợ / khách: icon chat ở thẻ "Thông tin khách" / "Thợ phụ trách" tab Tổng quan mở đúng cuộc.
- [ ] Khách: tab "Tin nhắn" thấy thợ + tên dự án chung; badge.
- [ ] Gửi chữ, gửi 1 / nhiều ảnh, xem ảnh to; mở 2 trình duyệt (thợ + khách, đăng nhập ảo) thấy tin tới ngay, "đang gõ…", "Đã xem".
- [ ] Tắt gateway rồi bật lại: app tự nối lại, tin gửi lúc rớt (lỗi) gửi lại được; không có tin hiện 2 lần.
- [x] Chat AI nhìn và chạy như cũ; `assistant_test.dart` không sửa mà xanh.
- [x] Không còn class chat private bị trùng (bong bóng / ô nhập / typing / avatar chỉ có 1 bản ở `common/widgets/chat/`).
- [ ] `scripts/test-all.ps1` xanh, `pnpm test:pg` xanh, `flutter analyze` sạch. Hai lệnh sau đạt, script tổng còn cần `uv`.
- [ ] Docs + openapi cập nhật ở [8].

### Lệch kế hoạch

Không.

### Câu hỏi còn mở

Không có câu hỏi cho Đợt 1. Các bước còn lại chờ đúng đợt được giao.
## Đợt 2 (AI kiến trúc)

### Commit theo bước

- [3] `933db7c` feat(E7): [3] quyền cuộc chat + API nhắn tin HTTP
- [4] `9c82ce9` feat(E7): [4] ChatHub, vé 1 lần và WebSocket chat

### Đã làm

- `conversationForUser` (`src/shared/access.ts`), module `src/modules/chats/` (`chats.schema.ts`, `chats.service.ts`,
  `chats.routes.ts`, `chats.ws.ts`), `src/realtime/{chat-hub.ts,ws-tickets.ts}`, `Deps.chatHub`, gói `@fastify/websocket` 11.
- Đúng các route ở mục [3]–[4] của kế hoạch. Điểm Flutter (đợt 3) cần biết:
  - `POST /v1/chats/ws-ticket` gửi body `{}` (Dio gửi `content-type: application/json` mà body rỗng thì Fastify trả 400).
  - WebSocket: `GET /v1/chats/ws?ticket=…`; vé sai / đã dùng / quá 30 s → server đóng mã **4401** → xin vé mới rồi nối lại.
    Server ping 30 s một lần (khung ping WebSocket, trình duyệt tự trả lời); app gửi `{"type":"ping"}` thì nhận `{"type":"pong"}`.
  - `conversation.read` gửi cho **cả 2 bên** (máy khác của chính mình cũng xoá chấm chưa đọc); app so `uid` để biết là
    bên kia đọc (cập nhật "Đã xem") hay mình đọc (cập nhật chưa đọc).
  - `message.new` cũng tới chính người gửi (dùng `clientMsgId` để thay tin "đang gửi", không hiện 2 lần).
  - Khách xem: `peer.name` = tên đơn vị hoặc tên thợ trong hồ sơ, không có hồ sơ thì "Thợ".
  - Ảnh: `POST /v1/chats/:id/attachments` (multipart, trường `file`, ≤ 10 ảnh, ≤ 10 MB) → `items[].id` → gửi trong
    `attachmentIds`. Ảnh chưa gửi chỉ người tải lên mở được URL gốc.

### Test

- `test/chats.test.ts` (7), `test/chats-ws.test.ts` (3, dùng `app.injectWS`). `pnpm typecheck` sạch,
  `pnpm test` 158 xanh (1 bỏ qua: chỉ chạy với pg), `pnpm test:pg` 159 xanh.
- Thử tay: gateway nghe cổng thật, `WebSocket` của Node mở bằng vé → gửi ping nhận pong.

### Lệch kế hoạch

- [4] `conversation.read` phát cho cả 2 bên thay vì chỉ bên kia (lý do ở trên).

### Bổ sung trước Đợt 3

- [6.0] ChatSocket (AI kiến trúc làm vì AI code không nhận phần xin vé): `apps/mobile/lib/src/features/direct_chat/data/chat_socket.dart`
  (`ChatRealtime` interface + `ChatSocket`: xin vé `POST /v1/chats/ws-ticket` body `{}`, mở `ws(s)://…/v1/chats/ws?ticket=`,
  ping 25 s, nối lại lùi dần 1 → 30 s, mã 4401 → xin vé mới ngay), đăng ký GetIt `ChatRealtime`, gói `web_socket_channel` 3.0.3,
  test `test/chat_socket_test.dart` (2), bản giả `test/helpers/fake_chat_realtime.dart`. `flutter analyze` sạch.

# ADR-0015: Nhắn tin thợ ↔ khách lưu ở PostgreSQL, realtime qua WebSocket của gateway

- Trạng thái: Đã chốt (2026-12-19, hung). Thay chữ "Firestore" ở dòng E7 của bảng nghiệp vụ.

## Bối cảnh
E7: thợ và khách nhắn tin trực tiếp (chữ, ảnh, ghi âm, file), lưu lịch sử, có "đã xem" và "đang gõ". Bảng nghiệp vụ
ban đầu ghi Firestore, nhưng ADR-0006 đã chốt Firebase chỉ làm Auth + FCM, dữ liệu nghiệp vụ ở Postgres, phân quyền ở
gateway. Dùng Firestore cho chat sẽ phải viết phân quyền lần 2 bằng Firestore rules và dữ liệu nằm 2 nơi.

hung chốt (19/12/2026):
- Phòng chat theo **cặp thợ ↔ khách** (1 dòng khách trong danh bạ của thợ = 1 phòng), không theo dự án.
  Thợ vào từ tab Khách hàng (chạm thẻ khách = mở chat; menu ⋮ giữ Sửa / Xoá) và từ icon nhắn tin ở thẻ "Thông tin
  khách" tab Tổng quan. Khách có tab "Tin nhắn", thấy tên các dự án chung với thợ đó.
- Thợ thêm khách là nhắn được ngay; khách thấy tin khi đã vào app (dòng khách có `linkedUid`, tức đã nhận 1 lời mời).
  Dự án xong vẫn nhắn bình thường; chưa xử lý mất quyền khi thu hồi lời mời.
- Tin đã gửi không sửa, không thu hồi. Có trả lời trích dẫn, đã xem, đang gõ, thông báo đẩy (Android).
- Giao diện **dùng chung** với chat AI (C5): tách thành phần chat ra `common/widgets/chat/`, sửa 1 chỗ ăn cả 2.

## Đã tham khảo
| Dự án / tài liệu | Lấy gì | Không lấy |
|---|---|---|
| Chatwoot (MIT, Rails + Postgres) | 1 cuộc = 1 cặp; mốc đã xem đặt **trên cuộc**, mỗi bên 1 cột (`agent_last_seen_at`, `contact_last_seen_at`); số chưa đọc = tin của bên kia sau mốc đó | ActionCable, mô hình inbox/nhiều nhân viên |
| Mattermost (MIT/AGPL) | Tải file trước → nhận id → gửi tin kèm danh sách id (`FileIds`); `pending_post_id` do app sinh để chống gửi trùng và hiện tin "đang gửi" | Kênh nhóm, thread, sửa/xoá tin |
| flyerhq/flutter_chat_ui v2 (Apache-2.0) | Ý tưởng giao diện: gom tin liên tiếp cùng người, vạch ngày, lưới ảnh, vuốt để trả lời, trạng thái gửi / lỗi / đã xem | **Không** dùng gói: hung muốn giữ giao diện chat AI hiện có và dùng chung |
| websocket.org, Heroku, Ably (hướng dẫn xác thực WebSocket) | Trình duyệt không đặt được header khi mở WebSocket → xin **vé 1 lần** (30 s) qua HTTP rồi mở `?ticket=`; không để ID token trong URL (lộ vào log) | |
| Cloudinary docs | Ghi âm upload `resource_type: video`, file khác `raw`, vẫn `type: authenticated` + URL ký có hạn | |
| `record` (ghi âm, có web), `just_audio` (phát, có web), `web_socket_channel` 3.x (`WebSocketChannel.connect`, chạy cả web; tự viết nối lại) | Gói Flutter | `IOWebSocketChannel` (chỉ dart:io) |

## Quyết định
1. **Lưu ở Postgres** (schema `app`): `chat_conversations` (1 dòng / khách trong danh bạ, `UNIQUE(client_id)`, mốc đã xem
   của thợ và của khách, thời điểm tin cuối), `chat_messages` (bất biến: không sửa, không xoá; `client_msg_id` duy nhất
   theo người gửi để gửi lại không trùng; `reply_to_id`), `chat_attachments` (ảnh / ghi âm / file trên Cloudinary).
2. **Gửi tin bằng HTTP** (`POST /v1/chats/:id/messages`), không gửi qua socket: dễ test, có mã lỗi, có idempotency.
   **WebSocket chỉ để đẩy sự kiện**: `message.new`, `conversation.read`, `typing`. Mất socket → app hỏi lại tin mới mỗi
   5 giây (`GET …/messages?after=`) cho tới khi nối lại được (lùi dần 1 → 30 s).
3. **Xác thực socket bằng vé**: `POST /v1/chats/ws-ticket` (đã đăng nhập như mọi API) → `{ ticket, expiresInS: 30 }`,
   mở `GET /v1/chats/ws?ticket=…`; vé dùng 1 lần, giữ trong RAM.
4. **Trung tâm phát sự kiện trong RAM** sau interface `ChatHub` (`deps.chatHub`). 1 instance gateway là đủ cho đồ án;
   chạy nhiều instance thì thay bản cài đặt bằng Postgres `LISTEN/NOTIFY` hoặc Redis, không đổi module.
5. **File** qua `FileStorage` (ADR-0007), thêm `resourceType` (`image` | `video` | `raw`), thư mục
   `handoff/chats/<conversationId>/<kind>/`. Không dùng bảng `photos` (bảng đó theo dự án).
6. **Thông báo đẩy** FCM qua interface `PushSender` (bản Firebase + bản giả cho test), chỉ Android, chỉ gửi khi người
   nhận không có socket nào đang mở phòng đó.

## Hệ quả
- Gateway thêm gói `@fastify/websocket`; Flutter thêm `web_socket_channel`, sau đó `record`, `just_audio`,
  `firebase_messaging`.
- G4 (22/12/2026) thêm tin hệ thống thanh toán (`senderRole = system`) cho cả hai bên qua `message.new`, tính vào số chưa đọc, không cho trả lời. Chat chỉ hiển thị kết quả đối soát theo [ADR-0011](0011-vietqr-bank-transfer-webhook.md).
- Chưa làm: tìm kiếm tin, chat nhóm, người dùng tự đính kèm báo giá / phát sinh vào tin, dọn file đã tải mà không gửi, mất quyền khi thu
  hồi lời mời, thông báo đẩy trên web / iOS.
- Làm theo 3 kế hoạch: `docs/ai-handoff/plans/E7a-chat-core.md`, `E7b-chat-voice-files-reply.md`, `E7c-chat-push.md`.

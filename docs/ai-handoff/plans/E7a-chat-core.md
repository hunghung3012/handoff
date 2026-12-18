# Kế hoạch: Nhắn tin thợ ↔ khách, phần lõi (chữ + ảnh, realtime, đã xem, đang gõ) + giao diện chat dùng chung

- Mã nghiệp vụ: E7 · Nhánh: `feature/E7a-chat-core` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md). Quyết định gốc: [ADR-0015](../../04-decisions/0015-direct-chat-postgres-websocket.md)
  (đọc trước, nhất là mục "Quyết định"). hung chốt 19/12/2026.
- Kế hoạch sau: `E7b-chat-voice-files-reply.md` (ghi âm, file, trả lời), `E7c-chat-push.md` (FCM). **Không làm phần của
  2 kế hoạch đó ở đây.**
- **Chia việc (hung chốt 19/12/2026):** cùng 1 nhánh `feature/E7a-chat-core`, làm theo 3 đợt:
  - **Đợt 1, AI code:** bước [1], [2], [5]. Xong push nhánh, ghi báo cáo tạm (`reports/E7a-chat-core.md`, mục "Đợt 1")
    rồi dừng.
  - **Đợt 2, AI kiến trúc (Claude):** bước [3], [4] (quyền cuộc chat, API HTTP, vé + WebSocket). AI code **không** làm
    2 bước này.
  - **Đợt 3, AI code:** `git pull` nhánh, rồi làm bước [6], [7], [8] (Flutter chỉ gọi API đã có từ đợt 2), viết tiếp báo
    cáo, chạy test cuối như mục 5. **Phần kết nối WebSocket đã có sẵn (commit [6.0] của AI kiến trúc):**
    `features/direct_chat/data/chat_socket.dart` (`ChatRealtime` + `ChatSocket`, đã đăng ký GetIt `ChatRealtime`), test giả
    `test/helpers/fake_chat_realtime.dart`. AI code **không sửa** file này, chỉ dùng `getIt<ChatRealtime>()`: `start()` sau
    đăng nhập, `stop()` khi đăng xuất, nghe `events` / `connection`, gọi `sendTyping`. Bỏ gạch đầu dòng `data/chat_socket.dart`
    ở bước [6].
- Kế hoạch này **được phép thêm thư viện** (PROTOCOL mục 7 không áp cho các gói sau): gateway `@fastify/websocket`
  (bản mới nhất hợp Fastify 5); Flutter `web_socket_channel` (3.x). Không thêm gói nào khác.

## 1. Mục tiêu (người dùng thấy gì)

**Thợ**
1. Tab **Khách hàng**: chạm thẻ khách → mở **màn chat** với khách đó (trước đây chạm = sửa). Menu ⋮ giữ nguyên
   **Sửa / Xoá**. Thẻ khách thêm 1 dòng xem trước tin cuối (chữ 13, xám; **đậm đen** nếu chưa đọc) + **chấm số chưa
   đọc** (tròn `ColorName.primary`, chữ trắng, quá 9 → "9+") đặt bên trái nút ⋮.
2. Icon tab **Khách hàng** ở thanh dưới có `Badge` tổng số tin chưa đọc.
3. Tab **Tổng quan** của dự án, thẻ **"Thông tin khách"**: thêm icon nhắn tin ở **bên phải tiêu đề** (tham số
   `trailing` của `SectionCard`, nằm trước chữ "Sửa"), chạm → mở màn chat với khách của dự án.
4. Thợ thêm khách xong là nhắn được ngay, kể cả khi khách chưa có app (có dải báo, xem mục 3.4).

**Khách**
5. Thanh dưới thêm tab thứ 4 **"Tin nhắn"** (icon `Icons.chat_bubble_outline` / chọn: `Icons.chat_bubble`), có `Badge`
   tổng chưa đọc. Màn danh sách: mỗi thợ 1 dòng: avatar chữ cái, **tên thợ** (tên đơn vị nếu có, không thì tên), giờ
   tin cuối, dòng **tên các dự án chung** (vd. `Căn hộ Vinhomes · Nhà phố Hà Đông`, chữ 12 màu primary, 1 dòng, …),
   dòng xem trước tin cuối + chấm chưa đọc. Chạm → màn chat.
6. Tab **Tổng quan**, thẻ **"Thợ phụ trách"**: thêm icon nhắn tin bên phải tương tự (cùng widget với bên thợ).

**Cả hai**
7. Màn chat: gửi **chữ** (≤ 4000 ký tự) và **ảnh** (chọn nhiều, tối đa 10 ảnh / lần, mỗi ảnh ≤ 10 MB; chụp ảnh trên
   điện thoại). Tin hiện **ngay** (đang gửi), lỗi thì bấm gửi lại. Tin của bên kia tới **tức thì** (WebSocket), mất mạng
   thì tự hỏi lại mỗi 5 giây và tự nối lại.
8. **Đã xem** dưới tin cuối của mình mà bên kia đã đọc. **"Đang gõ…"** (3 chấm nhảy) khi bên kia đang gõ.
9. Lịch sử lưu ở server: mở lại thấy hết, cuộn lên tải tin cũ (30 tin / lần).
10. Chat AI (C5) **trông y như cũ** nhưng dùng chung thành phần với chat này (sửa 1 chỗ ăn cả 2).

## 2. Phạm vi

Được sửa / thêm:
- Gateway: `src/modules/chats/**` (mới), `src/realtime/**` (mới), `src/storage/file-storage.ts` (thêm `resourceType`),
  `src/store/{types.ts,store.ts,memory-store.ts}`, `src/store/pg/{migrations.ts,pg-store.ts}`, `src/shared/access.ts`
  (thêm 1 hàm), `src/app.ts`, `src/deps.ts`, `src/main.ts` (nếu cần tạo hub), `src/shared/auth.ts` (chỉ thêm
  `/v1/chats/ws` vào `PUBLIC`, vì route này tự xác thực bằng vé), `test/chats*.test.ts` (mới), `test/helpers.ts`
  (thêm hub giả nếu cần), `package.json` + `pnpm-lock.yaml`.
- Flutter: `lib/src/common/widgets/chat/**` (mới) + export trong `common.dart`,
  `lib/src/features/assistant/presentation/{assistant_chat_screen.dart,widgets/chat_widgets.dart}` (chỉ thay phần dùng
  chung), `lib/src/features/direct_chat/**` (mới), `features/clients/presentation/clients_screen.dart`,
  `features/projects/presentation/overview_tab.dart`, `features/home/presentation/home_screen.dart`, `core/di/*`
  (đăng ký repository / socket / cubit), `pubspec.yaml` + `pubspec.lock`, test trong `apps/mobile/test/`.
- Docs + openapi ở mục 6.

Không được sửa: estimator, vision, assistant (Python), bảng `photos` và module `photos`, luồng lời mời, phần nội dung
riêng của chat AI (thẻ kết quả, gợi ý, form câu hỏi, lịch sử AI), các màn khác.

## 3. Hiện trạng code

| File | Đang làm gì |
|---|---|
| `services/gateway/src/store/types.ts` | `Client` (danh bạ của thợ: `id`, `contractorId`, `name`, `linkedUid?` = uid khách khi khách nhận lời mời), `Project` (`contractorId`, `clientId`, `clientUid?`), `ContractorProfile` (`displayName`, `companyName?`, `phoneE164?`) |
| `services/gateway/src/store/store.ts` | interface `Store`; `transaction(fn)` (Postgres có rollback) |
| `services/gateway/src/store/memory-store.ts`, `pg/pg-store.ts` | 2 bản cài đặt Store; pg dùng `table()` + `DEFS` (camelCase ↔ snake_case, cột `json`) |
| `services/gateway/src/store/pg/migrations.ts` | danh sách migration, mới nhất `0025_material_price_history` |
| `services/gateway/src/modules/invites/invites.service.ts:50` | nhận lời mời → `clients.update(inv.clientId, { linkedUid })` |
| `services/gateway/src/modules/clients/*` | CRUD danh bạ (chỉ thợ) |
| `services/gateway/src/modules/photos/photos.routes.ts` | mẫu nhận multipart nhiều file (`req.parts()`, `part.file.truncated`) |
| `services/gateway/src/storage/file-storage.ts` | `FileStorage` (Cloudinary `authenticated`, chỉ `resource_type: 'image'`), `FakeStorage` |
| `services/gateway/src/shared/access.ts` | `projectForUser` (thợ chủ / khách đã nhận lời mời, không quyền = 404) |
| `services/gateway/src/shared/auth.ts` | `registerAuth` hook `onRequest`; `PUBLIC` = đường không cần đăng nhập; `requireUser(req, ...roles)` |
| `services/gateway/src/app.ts`, `deps.ts` | đăng ký route; `Deps` truyền vào module (test truyền bản giả) |
| `apps/mobile/lib/src/features/assistant/presentation/widgets/chat_widgets.dart` | `part of` màn chat AI, class **private**: `_MessageBubble` (bong bóng xanh của thợ, nội dung AI), `_BotAvatar`, `_TypingIndicator` (shimmer), `_InputBar` (📎 + ô nhập bo tròn + nút gửi, key `attach` / `chat-input` / `send`), `_EmptyBody`, `_ResultCard`, `_FinalizedBar` |
| `apps/mobile/lib/src/features/assistant/presentation/assistant_chat_screen.dart` | màn chat AI, `ListView.builder` + các widget trên |
| `apps/mobile/lib/src/features/clients/presentation/clients_screen.dart` | `ClientsScreen`, `ClientCard` (chạm = `onEdit`; ⋮ = Sửa / Xoá), `ClientSheet` |
| `apps/mobile/lib/src/features/projects/presentation/overview_tab.dart` | thẻ "Thông tin khách" (thợ, `actionLabel: 'Sửa'`) và "Thợ phụ trách" (khách, "Xem") |
| `apps/mobile/lib/src/features/home/presentation/home_screen.dart` | thanh dưới: thợ 4 tab (Dự án, Báo giá, Khách hàng, Vật tư), khách 3 tab (Lời mời, Dự án, Báo giá) |
| `apps/mobile/lib/src/core/network/api_client.dart` | Dio + `X-Dev-User` hoặc `Bearer` ID token; `upload(...)` multipart có `onProgress` |
| `apps/mobile/lib/src/common/README.md` | danh sách thành phần dùng chung (thêm mục chat ở bước [7]) |
| `apps/mobile/test/clients_ui_test.dart:57` | đang chạm `client-c1` để **sửa** → phải đổi sang menu ⋮ → Sửa |

Thấy code khác bảng này → dừng, hỏi (PROTOCOL 1.2).

## 4. Các bước (mỗi bước 1 commit)

### [1] Migration + Store: bảng chat
`migrations.ts` thêm `0026_chats`:
```sql
CREATE TABLE ${s}.chat_conversations (
  id uuid PRIMARY KEY,
  contractor_id text NOT NULL,
  client_id uuid NOT NULL UNIQUE REFERENCES ${s}.clients(id) ON DELETE CASCADE,
  contractor_last_read_seq bigint NOT NULL DEFAULT 0,
  client_last_read_seq bigint NOT NULL DEFAULT 0,
  last_message_seq bigint NOT NULL DEFAULT 0,
  last_message_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX chat_conversations_contractor ON ${s}.chat_conversations (contractor_id, last_message_at DESC);
CREATE TABLE ${s}.chat_messages (
  id uuid PRIMARY KEY,
  seq bigserial UNIQUE,
  conversation_id uuid NOT NULL REFERENCES ${s}.chat_conversations(id) ON DELETE CASCADE,
  sender_uid text NOT NULL,
  sender_role text NOT NULL CHECK (sender_role IN ('contractor','client')),
  client_msg_id text NOT NULL CHECK (length(client_msg_id) BETWEEN 1 AND 64),
  text text CHECK (length(text) <= 4000),
  reply_to_id uuid REFERENCES ${s}.chat_messages(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (conversation_id, sender_uid, client_msg_id)
);
CREATE INDEX chat_messages_conv_seq ON ${s}.chat_messages (conversation_id, seq);
CREATE TABLE ${s}.chat_attachments (
  id uuid PRIMARY KEY,
  conversation_id uuid NOT NULL REFERENCES ${s}.chat_conversations(id) ON DELETE CASCADE,
  message_id uuid REFERENCES ${s}.chat_messages(id),
  uploaded_by text NOT NULL,
  kind text NOT NULL CHECK (kind IN ('image','audio','file')),
  public_id text NOT NULL,
  resource_type text NOT NULL CHECK (resource_type IN ('image','video','raw')),
  version bigint NOT NULL,
  format text NOT NULL,
  bytes int NOT NULL CHECK (bytes > 0),
  width int, height int, duration_ms int,
  file_name text CHECK (length(file_name) <= 200),
  mime text,
  sha256 text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX chat_attachments_message ON ${s}.chat_attachments (message_id);
```
(`reply_to_id`, `audio`, `file`, `duration_ms`, `file_name` dùng ở E7b; tạo luôn để khỏi thêm migration.) Tin nhắn
**không có** `updated_at` / `deleted_at`: bất biến (ADR-0015).

`types.ts` thêm `ChatConversation`, `ChatMessage` (`seq: number`), `ChatAttachment`. `store.ts` thêm:
```ts
clients.listByLinkedUid(uid): Promise<Client[]>;
chatConversations: {
  get(id); getByClientId(clientId); create(c); update(id, patch);
  listByContractor(contractorId); listByClientIds(clientIds: string[]);
};
chatMessages: {
  /** seq do store cấp, tăng dần. */
  create(m: Omit<ChatMessage, 'id' | 'seq' | 'createdAt'>): Promise<ChatMessage>;
  get(id); findByClientMsgId(conversationId, senderUid, clientMsgId);
  /** before: lấy `limit` tin có seq < before (mới nhất trước rồi đảo lại cũ → mới); after: seq > after, cũ → mới. */
  page(conversationId, q: { before?: number; after?: number; limit: number }): Promise<ChatMessage[]>;
  countUnread(conversationId, readerUid, afterSeq): Promise<number>;  // tin của NGƯỜI KHÁC có seq > afterSeq
  last(conversationId): Promise<ChatMessage | undefined>;
};
chatAttachments: { create(a); get(id); listByMessageIds(ids); setMessage(ids, messageId) };
```
Cài cả memory-store (seq = bộ đếm) và pg-store (thêm `DEFS`; `seq` bigserial đọc ra `number`).
Test: `test/chats-store.test.ts` chạy với memory, và với `pnpm test:pg` (theo cách các test store khác đang làm):
page before/after đúng thứ tự, `countUnread` bỏ tin của chính mình, `findByClientMsgId`.

### [2] FileStorage có `resourceType`
`upload(data, { folder, publicId, resourceType?: 'image' | 'video' | 'raw' })` (mặc định `'image'`, code cũ không đổi),
`originalUrl({ publicId, format, resourceType? })`, `thumbnailUrl` giữ cho ảnh. Cloudinary truyền `resource_type`
tương ứng; `FakeStorage` lưu và trả lại `resourceType`. Test hiện có của photos phải xanh không sửa.

### [3] Module `chats`: quyền + API HTTP
`src/shared/access.ts` thêm:
```ts
/** E7 [3]: thợ chủ cuộc chat, hoặc khách có linkedUid = uid của dòng khách đó. Không quyền = 404. */
export async function conversationForUser(store, user, id): Promise<{ conv: ChatConversation; client: Client; role: 'contractor' | 'client' }>
```
`src/modules/chats/{chats.schema.ts, chats.service.ts, chats.routes.ts}`; mọi route `requireUser(req, 'contractor', 'client')`:

| Route | Ai | Làm gì |
|---|---|---|
| `GET /v1/chats` | cả hai | Danh sách cuộc của tôi, tin mới nhất trước. Thợ: các cuộc **đã có ít nhất 1 tin** (danh bạ tự ghép). Khách: mọi dòng khách có `linkedUid = uid` (`clients.listByLinkedUid`), kể cả chưa có tin (để khách thấy thợ và nhắn trước); dòng nào chưa có cuộc thì **tạo cuộc** lúc này (lấy hoặc tạo, an toàn khi gọi song song nhờ `UNIQUE(client_id)`: trùng thì đọc lại). Mỗi mục là `ChatSummary` (dưới). |
| `GET /v1/chats/unread-count` | cả hai | `{ total }` |
| `POST /v1/chats/by-client/:clientId` | thợ | Lấy hoặc tạo cuộc cho khách trong danh bạ của mình (khách của thợ khác → 404). Trả `ChatSummary`. |
| `POST /v1/chats/by-project/:projectId` | cả hai | Quyền dự án theo `projectForUser`; lấy hoặc tạo cuộc cho `project.clientId`. Trả `ChatSummary`. |
| `GET /v1/chats/:id` | cả hai | `ChatSummary` |
| `GET /v1/chats/:id/messages?before=&after=&limit=` | cả hai | `{ items: ChatMessageDto[] (cũ → mới), hasMore }`, `limit` 1..50, mặc định 30 |
| `POST /v1/chats/:id/attachments` | cả hai | multipart, trường `file` lặp ≤ 10, **chỉ ảnh** ở E7a (jpeg/png/webp/heic, ≤ 10 MB mỗi ảnh, kiểm bằng `format` Cloudinary trả + kích thước buffer). Thư mục `handoff/chats/<convId>/image/`, `publicId` = sha256. Trả `{ items: AttachmentDto[] }` (chưa gắn tin). |
| `POST /v1/chats/:id/messages` | cả hai | Body `{ clientMsgId, text?, attachmentIds?: string[] (≤ 10) }`. `text` trim; phải có chữ hoặc ≥ 1 file. File phải của chính người gửi, cùng cuộc, chưa gắn tin. Trong `store.transaction`: tạo tin, gắn file, cập nhật `last_message_seq/at`, **đặt luôn mốc đã đọc của người gửi = seq tin này**. Trùng `clientMsgId` → trả tin cũ, status 200 (mới: 201). Sau transaction: `chatHub.publish` (bước [4]). |
| `POST /v1/chats/:id/read` | cả hai | Body `{ seq }`. Mốc đã đọc của tôi = `max(cũ, min(seq, last_message_seq))`; có đổi thì phát `conversation.read` cho bên kia. Trả `{ lastReadSeq }`. |
| `GET /v1/chat-attachments/:id/url` | cả hai | URL gốc ký 1 giờ (kiểm quyền qua cuộc của file) |

DTO (thêm vào openapi ở bước [8]):
```ts
ChatSummary = { id, clientId, contractorId,
  peer: { name, phone?: string, hasAccount: boolean },  // thợ xem: tên khách trong danh bạ; khách xem: companyName || displayName của thợ
  projects: { id, name }[],                             // dự án chung (khách: chỉ dự án đã nhận lời mời)
  lastMessage: { seq, preview, senderUid, createdAt } | null,  // preview: chữ (cắt 80) | "[Ảnh]" | "[n ảnh]"
  unread: number, myLastReadSeq: number, peerLastReadSeq: number }
ChatMessageDto = { id, seq, conversationId, senderUid, senderRole, clientMsgId, text?, attachments: AttachmentDto[], createdAt }
AttachmentDto = { id, kind, thumbUrl?, width?, height?, bytes, format, mime?, fileName?, durationMs? }
```
`thumbUrl` = `files.thumbnailUrl` (ảnh). Không trả `publicId`.
Lỗi: không quyền → 404 `NOT_FOUND`; sai dữ liệu → 400 `VALIDATION_ERROR` (Zod); file quá cỡ → `PAYLOAD_TOO_LARGE`.

### [4] Realtime: `ChatHub` + vé + WebSocket
- `src/realtime/chat-hub.ts`:
  ```ts
  /** E7 [4]: phát sự kiện chat tới các socket đang mở của từng uid. Bản RAM cho 1 instance (ADR-0015). */
  export interface ChatHub {
    attach(uid: string, send: (event: ChatEvent) => void): () => void;   // trả hàm gỡ
    publish(uids: string[], event: ChatEvent): void;
    isOnline(uid: string): boolean;
  }
  export type ChatEvent =
    | { type: 'message.new'; conversationId: string; message: ChatMessageDto }
    | { type: 'conversation.read'; conversationId: string; uid: string; lastReadSeq: number }
    | { type: 'typing'; conversationId: string; uid: string };
  export function createMemoryChatHub(): ChatHub
  ```
  `message.new` gửi cho **cả 2 bên** (người gửi mở nhiều máy cũng thấy). `Deps` thêm `chatHub: ChatHub`; `buildApp`
  test mặc định `createMemoryChatHub()`.
- `src/realtime/ws-tickets.ts`: `issue(user) → ticket` (32 byte ngẫu nhiên base64url, sống 30 s), `redeem(ticket) →
  AuthUser | undefined` (xoá ngay khi dùng; quá hạn → undefined). Dọn vé hết hạn khi `issue`.
- Routes (trong `chats.routes.ts` hoặc `chats.ws.ts`): đăng ký `@fastify/websocket` ở `app.ts`.
  - `POST /v1/chats/ws-ticket` → `{ ticket, expiresInS: 30 }`.
  - `GET /v1/chats/ws?ticket=` (`websocket: true`): thêm đường này vào `PUBLIC` của `auth.ts`; vé sai / hết hạn → đóng
    với mã `4401`. Hợp lệ → `chatHub.attach`. Nhận từ app: `{type:'typing', conversationId}` (kiểm quyền bằng
    `conversationForUser`, rồi publish cho **bên kia**; server tự bỏ qua nếu cùng uid gửi typing < 2 s trước) và
    `{type:'ping'}` → `{type:'pong'}`. JSON hỏng → bỏ qua. Đóng socket → gỡ khỏi hub.
- Test `test/chats-ws.test.ts`: dùng `app.listen({ port: 0 })` + `WebSocket` có sẵn của Node 22 (hoặc gói `ws` mà
  `@fastify/websocket` đã kéo về) hoặc `app.injectWS` nếu bản plugin có: vé dùng 2 lần bị từ chối; khách A gửi tin →
  thợ nhận `message.new`; typing chuyển sang bên kia, không vọng lại người gõ; khách không có quyền gửi typing cho
  cuộc khác → không ai nhận.

### [5] Giao diện chat dùng chung (`common/widgets/chat/`) + chat AI chuyển sang dùng
Tạo `lib/src/common/widgets/chat/` (mỗi file 1 dòng doc có `E7 [5]`), export qua `common.dart`:

| File | Thành phần | Lấy từ |
|---|---|---|
| `chat_bubble.dart` | `ChatBubble({required bool mine, required Widget child, bool tail = true, EdgeInsets? padding, Color? color})`: mine = nền `ColorName.primary`, chữ trắng, bo 18 / góc đuôi dưới-phải 4; không mine = nền `ColorName.grayF3`, bo 18 / góc đuôi dưới-trái 4; `tail: false` thì 4 góc 18; rộng tối đa `0.72.sw`; bóng như bong bóng thợ hiện tại | bong bóng thợ trong `_MessageBubble` |
| `chat_input_bar.dart` | `ChatInputBar({controller, busy, onSend, onAttach?, hintText, location?, trailingExtra?})`, giữ key `attach`, `chat-input`, `send`; `onAttach == null` thì ẩn 📎; `trailingExtra` chừa chỗ nút mic cho E7b | `_InputBar` |
| `chat_typing.dart` | `ChatShimmerTyping` (đúng bản AI hiện tại, key `typing`) + `ChatDotsTyping` (bong bóng xám 3 chấm nhảy lần lượt, 1 vòng 1,2 s; key `dots-typing`) | `_TypingIndicator` |
| `chat_avatar.dart` | `ChatAvatar.initial(name, {size = 32})` (tròn, nền `primary` alpha 0.12, chữ cái đầu viết hoa màu primary, đậm) và `ChatAvatar.icon(IconData, {size})` | `_BotAvatar` |
| `chat_date_divider.dart` | `ChatDateDivider(DateTime)`: viên thuốc giữa màn, nền `grayF3`, chữ 12 `gray77`: "Hôm nay" / "Hôm qua" / "Thứ Hai, 15/12" (trong 7 ngày) / "15/12/2025" | mới |
| `chat_image_grid.dart` | `ChatImageGrid(images: List<ChatImageItem>, onTap(index))`: 1 ảnh rộng tối đa 220, theo tỉ lệ (kẹp 0,5–2), bo 14; 2 ảnh 2 ô vuông cạnh nhau; ≥ 3 ảnh lưới 3 cột, tối đa 6 ô, ô cuối phủ "+N"; ảnh đang tải có lớp mờ + vòng % (`progress`); `ChatImageViewer.open(context, urls, initial)`: nền đen, `PageView` + `InteractiveViewer`, nút đóng, "2/5" | mới |
| `chat_message_status.dart` | `ChatMessageStatus(state: sending/sent/failed, time)`: giờ `HH:mm` 11 `gray99` + icon (đồng hồ / ✓ / ⚠ đỏ) | mới |

Chat AI: `_BotAvatar`, `_TypingIndicator`, `_InputBar`, phần bong bóng thợ của `_MessageBubble` **thay bằng** các thành
phần trên (xoá class private đã thay). Nội dung riêng AI (`_EmptyBody`, `_ResultCard`, `_FinalizedBar`, nội dung tin AI)
giữ nguyên. Yêu cầu: `test/assistant_test.dart` xanh **không sửa**; giao diện chat AI nhìn không đổi (so ảnh trước /
sau bằng `apps/mobile/screenshots/chat_shot.dart` nếu chạy được, ghi kết quả vào báo cáo).
Test `test/chat_widgets_test.dart`: `ChatBubble` mine / không mine đúng màu; `ChatInputBar` nút gửi tắt khi rỗng, ẩn 📎
khi `onAttach` null; `ChatDateDivider` 4 kiểu chữ (truyền `now` để test được); `ChatImageGrid` 1 / 2 / 7 ảnh (thấy "+1").

### [6] Feature `direct_chat` ở Flutter: dữ liệu + socket + màn chat
Đặt tên `DirectChat…` để không trùng `Conversation` / `ChatMessage` của chat AI.
- `domain/direct_chat.dart`: `DirectChatSummary`, `DirectMessage` (+ trạng thái cục bộ `sending | sent | failed`, ảnh
  cục bộ `bytes` khi đang gửi), `DirectAttachment`, `fromJson`.
- `data/direct_chat_repository.dart`: gọi đúng các route ở [3] qua `ApiClient` (ảnh dùng `ApiClient.upload` có
  `onProgress`).
- `data/chat_socket.dart`: `ChatSocket` (GetIt singleton) — xin vé → `WebSocketChannel.connect(ws(s)://…/v1/chats/ws?ticket=)`
  (đổi `http`→`ws`, `https`→`wss` từ `AppConfig.apiBaseUrl`), `Stream<ChatEvent> events`, `sendTyping(convId)`, ping 25 s;
  rớt → nối lại lùi dần 1, 2, 4 … 30 s; `Stream<bool> connected`. Đăng xuất → đóng. Không dùng `dart:io`.
- `presentation/chat_unread_cubit.dart`: `ChatUnreadCubit` (GetIt singleton, tạo sau khi đăng nhập): giữ `total` +
  `Map<convId, DirectChatSummary>`; tải `GET /v1/chats` lúc mở app, cập nhật theo `message.new` / `conversation.read`
  từ socket; hỏi lại mỗi 30 s khi socket rớt. Thanh dưới và danh sách đọc từ đây.
- `presentation/direct_chat_cubit.dart`: 1 cuộc: tải trang đầu, tải cũ hơn, gửi chữ (sinh `clientMsgId` = 16 byte
  `Random.secure()` dạng hex, **không** thêm gói uuid; hiện ngay `sending`), gửi ảnh (hiện ngay với ảnh cục bộ + %, tải xong mới `POST messages`), gửi lại khi `failed`, nhận
  `message.new` (bỏ trùng theo `id` và `clientMsgId`), `conversation.read`, `typing` (ẩn sau 5 s hoặc khi có tin của
  người đó), báo đã đọc khi màn đang mở và có tin mới của bên kia (gom 1 lần / 1 s). Socket rớt → hỏi
  `messages?after=<seq lớn nhất>` mỗi 5 s.
- `presentation/direct_chat_screen.dart` — **thiết kế** (đồng bộ với chat AI, dùng thành phần [5], chỉ dùng
  `ColorName`, `AppText`, `.w/.h/.sp/.r`):
  - Đầu trang `AppPageHeader(titleWidget: …)`: `ChatAvatar.initial` 36 + cột (tên đậm 16, 1 dòng; dòng phụ 12 `gray77`:
    thợ xem → SĐT khách, khách xem → tên các dự án chung nối " · "). `actions`: nút gọi điện (`url_launcher` `tel:`)
    khi có SĐT.
  - Thợ mở chat với khách **chưa có app**: dải dưới đầu trang nền cam nhạt (`Colors.orange.shade50`, chữ
    `orange.shade800` 12): "Khách chưa vào app. Tin nhắn sẽ hiện khi khách đăng nhập và nhận lời mời."
  - Nền vùng tin trắng. `ListView.builder(reverse: true)`. Gom tin liên tiếp cùng người gửi cách nhau ≤ 5 phút: trong
    nhóm cách 2 h, giữa nhóm 12 h, `tail` chỉ ở tin cuối nhóm, giờ + trạng thái chỉ dưới tin cuối nhóm. Bên kia:
    `ChatAvatar.initial` 28 cạnh tin cuối nhóm (tin khác chừa chỗ trống 28). `ChatDateDivider` khi sang ngày.
  - Tin có ảnh: `ChatImageGrid` không nền bong bóng; có chữ thì chữ là 1 `ChatBubble` ngay dưới. Chạm ảnh →
    `ChatImageViewer` (xin URL gốc qua `/v1/chat-attachments/:id/url`, tạm hiện thumb).
  - Tin lỗi: viền đỏ mảnh + dòng "Gửi lỗi · Chạm để gửi lại" (11, đỏ). "Đã xem" (11, `gray99`) dưới **tin mới nhất của
    mình** có `seq <= peerLastReadSeq`.
  - Giữ lâu bong bóng chữ → `showModalBottomSheet` 1 mục "Sao chép" (E7b thêm "Trả lời").
  - Đang gõ: `ChatDotsTyping` ở cuối danh sách, bên trái.
  - Cuộn lên gần đầu → tải cũ hơn (vòng nhỏ ở trên). Đang cuộn xa đáy mà có tin mới → nút tròn "↓" góc dưới phải có
    chấm số tin mới; chạm → xuống đáy.
  - Trống: giữa màn `ChatAvatar.initial` 64 + "Bắt đầu trò chuyện với {tên}" (16 đậm) + "Tin nhắn được lưu lại, cả hai
    bên đều xem được." (13 `gray77`).
  - Dưới cùng `ChatInputBar(hintText: 'Nhắn tin…', onAttach: …)`; 📎 mở `AppBottomSheet` 2 mục: "Ảnh từ thư viện"
    (`image_picker` `pickMultiImage`, tối đa 10) và "Chụp ảnh" (ẩn trên web). Gõ chữ → `sendTyping` tối đa 1 lần / 3 s.
  - Hàm mở dùng chung: `openDirectChat(context, {String? clientId, String? projectId, String? conversationId})`
    (gọi `by-client` / `by-project` rồi push màn).
- Test `test/direct_chat_test.dart` (repository + socket giả): mở màn thấy tin cũ → mới, có vạch ngày; gửi chữ hiện
  ngay rồi thành ✓; lỗi → "Gửi lỗi", chạm gửi lại thành công; sự kiện `message.new` của bên kia hiện ra và gọi `read`;
  trùng `clientMsgId` không hiện 2 lần; typing hiện rồi tự ẩn; "Đã xem" đúng tin; dải "Khách chưa vào app".

### [7] Gắn vào các màn: Khách hàng, Tổng quan, thanh dưới, tab Tin nhắn của khách
- `clients_screen.dart`: `ClientCard` thêm `onTap` (mở chat) tách khỏi `onEdit`; menu ⋮ giữ Sửa / Xoá. Thêm dòng xem
  trước + chấm chưa đọc lấy từ `ChatUnreadCubit` theo `clientId`. Sửa `test/clients_ui_test.dart`: sửa khách qua
  `client-menu-c1` → "Sửa"; thêm test chạm thẻ mở chat.
- `overview_tab.dart`: thẻ "Thông tin khách" `trailing:` nút icon chat (`AppCircleButton`, icon
  `Icons.chat_bubble_outline_rounded` màu primary, nền primary alpha 0.1, key `overview-chat`) →
  `openDirectChat(projectId: id)`; thẻ "Thợ phụ trách" làm y như vậy (cùng widget, tách 1 widget nhỏ `_ChatIconButton`).
- `home_screen.dart`: khách thêm tab 4 "Tin nhắn" → `DirectChatsScreen`; thợ `Badge` trên icon Khách hàng, khách
  `Badge` trên icon Tin nhắn (`Badge.count`, ẩn khi 0). Lưu ý dòng `final tab = !isContractor && _tab == 3 ? 0 : _tab;`
  hiện chặn khách vào tab 3 → sửa cho khách được vào tab 3 mới.
- `presentation/direct_chats_screen.dart` (khách) — thiết kế: đầu trang như tab Khách hàng ("Tin nhắn", 24 đậm). Dòng:
  `ChatAvatar.initial` 48, tên thợ 16 đậm + giờ tin cuối bên phải (12 `gray99`: `HH:mm` hôm nay / "Hôm qua" /
  `dd/MM`), dòng dự án (icon nhà 12 + tên dự án nối " · ", 12 primary, 1 dòng), dòng xem trước (13; chưa đọc thì đậm
  `black07` + chấm số bên phải). Ngăn cách bằng `Divider` thụt trái 76. Dùng `AsyncView` (khung chờ shimmer như tab
  Khách hàng, trống: icon chat 60 trong vòng xám 120 + "Chưa có tin nhắn" + "Thợ của bạn sẽ nhắn ở đây sau khi bạn
  nhận lời mời.").
- Test: `test/direct_chats_screen_test.dart` (danh sách, chưa đọc đậm, chạm mở chat), sửa / thêm test thanh dưới và
  tab Tổng quan nếu có (`project_detail_test.dart`: có nút `overview-chat`).

### [8] Docs + openapi
Xem mục 6. Commit `docs(E7): [8] …`.

## 5. Test bắt buộc
- Gateway: `test/chats-store.test.ts`, `test/chats.test.ts` (HTTP), `test/chats-ws.test.ts`. Trong `chats.test.ts` tối thiểu:
  thợ mở cuộc theo khách của mình (2 lần cùng id), khách của thợ khác → 404; khách chưa có `linkedUid` không thấy cuộc,
  có rồi thấy cả khi chưa có tin; `by-project` cho khách đã nhận lời mời được, khách chưa nhận → 404; gửi chữ rỗng → 400;
  4001 ký tự → 400; gửi 2 lần cùng `clientMsgId` → 1 tin (201 rồi 200); gắn file của người khác / đã gắn → 400; 11
  file → 400; phân trang `before`/`after`; `unread` và `read` (không giảm mốc, không vượt `last_message_seq`);
  `lastMessage.preview` "[2 ảnh]"; danh sách thợ bỏ cuộc chưa có tin.
- Flutter: `chat_widgets_test.dart`, `direct_chat_test.dart`, `direct_chats_screen_test.dart`, `clients_ui_test.dart`
  (sửa), `assistant_test.dart` (không sửa, phải xanh).
- Chạy cuối: `scripts/test-all.ps1` 1 lần (đổi API + migration + 2 phần), thêm `pnpm test:pg`.

## 6. Docs
- `docs/01-requirements/business-table.md` dòng E7: "Nhắn tin thợ ↔ khách (chữ, ảnh, ghi âm, file)", Xử lý "N +
  Postgres + WebSocket (ADR-0015)", trạng thái `wip (chữ + ảnh, realtime, đã xem)`.
- `docs/02-architecture/data-model.md`: 3 bảng chat. `docs/02-architecture/architecture.md`: dòng gateway thêm
  "WebSocket chat"; mục "Luồng gọi" thêm 1 dòng app ⇄ `/v1/chats/ws`.
- `docs/03-services/gateway.md`: module `chats`, `ChatHub`, vé WS. `docs/03-services/mobile.md`: `direct_chat`, thành
  phần `common/widgets/chat/`. `apps/mobile/lib/src/common/README.md`: thêm dòng chat.
- `packages/api-contracts/openapi.yaml`: các route + schema ở [3], [4].
- `docs/05-references/sources.md`: thêm dòng **Chat** (Chatwoot, Mattermost, flutter_chat_ui: lấy gì / không lấy, như
  ADR-0015).

## 7. Tiêu chí xong
- [ ] Migration `0026_chats` chạy được trên DB trống và DB đang có dữ liệu (`pnpm db:migrate` 2 lần không lỗi).
- [ ] Thợ: chạm thẻ khách mở chat; ⋮ vẫn Sửa / Xoá; thẻ có xem trước + chấm chưa đọc; badge tab Khách hàng.
- [ ] Thợ / khách: icon chat ở thẻ "Thông tin khách" / "Thợ phụ trách" tab Tổng quan mở đúng cuộc.
- [ ] Khách: tab "Tin nhắn" thấy thợ + tên dự án chung; badge.
- [ ] Gửi chữ, gửi 1 / nhiều ảnh, xem ảnh to; mở 2 trình duyệt (thợ + khách, đăng nhập ảo) thấy tin tới ngay,
      "đang gõ…", "Đã xem".
- [ ] Tắt gateway rồi bật lại: app tự nối lại, tin gửi lúc rớt (lỗi) gửi lại được; không có tin hiện 2 lần.
- [ ] Chat AI nhìn và chạy như cũ; `assistant_test.dart` không sửa mà xanh.
- [ ] Không còn class chat private bị trùng (bong bóng / ô nhập / typing / avatar chỉ có 1 bản ở `common/widgets/chat/`).
- [ ] `scripts/test-all.ps1` xanh, `pnpm test:pg` xanh, `flutter analyze` sạch.
- [ ] Docs + openapi cập nhật.

## 8. Ngoài phạm vi
Ghi âm, file, trả lời trích dẫn (E7b); thông báo đẩy (E7c); sửa / thu hồi tin (hung chốt không làm); tìm kiếm tin; chat
nhóm; gắn báo giá vào tin; dọn file tải lên mà không gửi; trạng thái "đang hoạt động"; mất quyền khi thu hồi lời mời.

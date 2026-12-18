# Kế hoạch: Nhắn tin thợ ↔ khách, phần 3 (thông báo đẩy FCM trên Android)

- Mã nghiệp vụ: E7 · Nhánh: `feature/E7c-chat-push` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md). Quyết định gốc: [ADR-0015](../../04-decisions/0015-direct-chat-postgres-websocket.md) mục 6.
- **Chỉ bắt đầu khi E7a đã merge vào `main`** (E7b không bắt buộc; nếu E7b đã merge thì dùng preview của E7b).
  Code khác mô tả → dừng, hỏi.
- Được phép thêm thư viện: Flutter `firebase_messaging` (bản hợp với `firebase_core` đang dùng). Gateway dùng
  `firebase-admin` đã có (`firebase-admin/messaging`). Gói khác → hỏi.
- Cần người làm (PROTOCOL mục 7): thử trên máy Android thật / máy ảo có Google Play. **Không** tự sửa cấu hình Firebase
  Console; thiếu gì thì ghi vào báo cáo để hung làm.

## 1. Mục tiêu (người dùng thấy gì)
1. Trên Android, lần đầu vào app sau khi đăng nhập: xin quyền thông báo (Android 13+). Từ chối → app vẫn chạy, không hỏi
   lại tự động.
2. Có tin mới khi app đóng / chạy nền / đang ở màn khác: thông báo hệ thống, tiêu đề = tên người gửi (như người nhận
   thấy trong app), nội dung = chữ (cắt 100) hoặc "[Ảnh]" / "[2 ảnh]" / "[Ghi âm]" / "[Tệp] tên". Các tin cùng cuộc gộp
   1 thông báo (cùng `tag` = id cuộc, tin sau thay tin trước).
3. Chạm thông báo → mở app vào đúng màn chat đó (cả khi app đã tắt hẳn).
4. Đang mở **đúng màn chat đó** → không thông báo (tin hiện qua WebSocket). Đang mở app ở màn khác → không hiện thông báo
   hệ thống, chỉ badge tăng (đã có từ E7a).
5. Đăng xuất → máy này không nhận thông báo của tài khoản đó nữa.

Web và iOS: không làm.

## 2. Phạm vi
Được sửa / thêm:
- Gateway: `src/push/**` (mới: `push-sender.ts`), `src/modules/devices/**` (mới), `src/modules/chats/chats.service.ts`
  (gọi push sau khi gửi tin), `src/realtime/chat-hub.ts` (thêm "đang xem cuộc nào"), `src/modules/chats/*ws*`
  (nhận `focus` / `blur`), `src/store/*` + `src/store/pg/{migrations.ts,pg-store.ts}` (bảng `device_tokens`),
  `src/deps.ts`, `src/app.ts`, `src/main.ts`, test mới.
- Flutter: `lib/src/core/push/**` (mới), `features/direct_chat/**` (gửi focus / blur, mở màn từ thông báo),
  `core/session/*` (đăng ký / huỷ token khi đăng nhập / đăng xuất: chỉ thêm lời gọi), `main.dart` (handler nền),
  `android/app/src/main/AndroidManifest.xml` (quyền `POST_NOTIFICATIONS`, kênh mặc định), `pubspec.yaml` + lock.
- Docs + openapi.
Không được sửa: logic gửi tin, giao diện chat, chat AI, Firebase Console.

## 3. Hiện trạng code
| File | Đang làm gì |
|---|---|
| `services/gateway/src/shared/token-verifier.ts:111` | khởi tạo `firebase-admin` app (`initializeApp` + `applicationDefault()`) khi `AUTH_MODE=firebase` |
| `services/gateway/src/config.ts` | `AUTH_MODE` `dev` / `firebase`, `FIREBASE_PROJECT_ID` |
| `services/gateway/src/realtime/chat-hub.ts` (E7a) | `attach`, `publish`, `isOnline` |
| `services/gateway/src/modules/chats/chats.service.ts` (E7a) | gửi tin trong transaction rồi `chatHub.publish` |
| `apps/mobile/android/app/build.gradle.kts` | đã có plugin `com.google.gms.google-services`, `google-services.json` có sẵn |
| `apps/mobile/lib/src/core/session/` | `signOut()` |
| `apps/mobile/pubspec.yaml` | `firebase_core`, `firebase_auth`; chưa có `firebase_messaging` |

## 4. Các bước (mỗi bước 1 commit)

### [1] Bảng + API thiết bị
Migration `0027_device_tokens`:
```sql
CREATE TABLE ${s}.device_tokens (
  token text PRIMARY KEY CHECK (length(token) <= 4096),
  uid text NOT NULL,
  platform text NOT NULL CHECK (platform IN ('android')),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX device_tokens_uid ON ${s}.device_tokens (uid);
```
Store `deviceTokens: { upsert(token, uid, platform); remove(token); removeForUid(token, uid); listByUid(uid) }`
(1 token chỉ thuộc 1 uid: đăng nhập tài khoản khác trên cùng máy → chuyển chủ).
Routes `src/modules/devices/`: `PUT /v1/me/devices` `{ token, platform: 'android' }` → 204;
`DELETE /v1/me/devices` `{ token }` → 204 (chỉ xoá nếu token đang thuộc người gọi). Test.

### [2] `PushSender` + gửi khi có tin
- `src/push/push-sender.ts`:
  ```ts
  /** E7c [2]: gửi thông báo đẩy. Bản Firebase (AUTH_MODE=firebase) và bản giả (dev / test: ghi lại để test đọc). */
  export interface PushSender {
    send(tokens: string[], msg: { title: string; body: string; data: Record<string, string>; tag: string }):
      Promise<{ invalidTokens: string[] }>;
  }
  ```
  Bản Firebase: `getMessaging().sendEachForMulticast` (≤ 500 token / lần), `android: { priority: 'high',
  notification: { tag, channelId: 'chat' } }`, `data: { type: 'chat', conversationId }`. Token lỗi
  `messaging/registration-token-not-registered` hoặc `messaging/invalid-registration-token` → trả trong
  `invalidTokens`. Dùng lại firebase-admin app đã khởi tạo (tách hàm lấy app dùng chung với `token-verifier.ts` nếu
  cần, không khởi tạo 2 lần).
- `ChatHub` thêm `focus(uid, socketId, conversationId | null)` và `isViewing(uid, conversationId): boolean`. Socket nhận
  `{type:'focus', conversationId}` / `{type:'blur'}`; đóng socket = blur.
- `chats.service.ts`: sau khi gửi tin (chỉ tin **mới**, không phải gửi lại trùng `clientMsgId`): người nhận là bên kia
  (khách chưa có `linkedUid` → bỏ). Nếu `isOnline(uid)` → không đẩy (app đang mở, badge lo). Ngược lại lấy token, gửi,
  xoá `invalidTokens`. Gửi **không chặn** response và lỗi push chỉ ghi log `warn` (không làm hỏng việc gửi tin).
- Test: bản giả ghi lại lời gọi; bên nhận online → không gửi; offline → gửi đúng tiêu đề / nội dung / data; token lỗi
  bị xoá; push lỗi vẫn trả 201.

### [3] Flutter: nhận token, xin quyền, mở màn từ thông báo
- `lib/src/core/push/push_service.dart`: `PushService` (interface + bản Firebase + bản rỗng cho web / test).
  Sau đăng nhập (Android): `requestPermission()`, `getToken()` → `PUT /v1/me/devices`; `onTokenRefresh` → gửi lại.
  `signOut()` → `DELETE /v1/me/devices` rồi `deleteToken()`.
- Tạo kênh Android `chat` ("Tin nhắn", độ ưu tiên cao): khai trong `AndroidManifest.xml`
  (`com.google.firebase.messaging.default_notification_channel_id` = `chat`); tạo kênh ở lần chạy đầu (nếu cần mã
  Kotlin nhỏ trong `MainActivity`, ghi rõ trong báo cáo).
- `FirebaseMessaging.onBackgroundMessage` (hàm top-level trong `main.dart`, không làm gì thêm: thông báo do hệ thống
  hiện). `getInitialMessage()` + `onMessageOpenedApp` → nếu `data.type == 'chat'` → `openDirectChat(conversationId:)`
  sau khi phiên sẵn sàng. `onMessage` (app đang mở) → bỏ qua (WebSocket lo).
- Màn chat gửi `focus` khi mở / quay lại foreground, `blur` khi rời / app vào nền (`AppLifecycleListener`).
- `ChatSocket` **đóng** khi app vào nền (`paused` / `hidden`) và mở lại khi `resumed` (kéo tin bị lỡ bằng
  `GET /v1/chats` + `messages?after=`). Nếu không đóng, Android giữ socket thêm một lúc → gateway tưởng còn online và
  không đẩy thông báo.
- Test: `PushService` giả: đăng nhập gọi đăng ký token, đăng xuất gọi huỷ; thông báo có `conversationId` mở đúng màn.

### [4] Docs + openapi
`business-table.md` E7 → `done` (ghi "thông báo đẩy: Android"); `docs/setup/firebase.md` (FCM: cần bật Cloud Messaging
API trong Console nếu chưa, cách thử bằng máy ảo có Google Play); `gateway.md`, `mobile.md`, `data-model.md`,
`openapi.yaml` (`/v1/me/devices`).

## 5. Test bắt buộc
Như mục 4. Chạy cuối `scripts/test-all.ps1` 1 lần + `pnpm test:pg`.

## 6. Docs
Như bước [4].

## 7. Tiêu chí xong
- [ ] Máy Android: đăng nhập khách, tắt app; thợ (web) gửi tin → máy hiện thông báo tên thợ + nội dung; chạm → mở đúng
      chat. Nhiều tin cùng cuộc gộp 1 thông báo.
- [ ] Đang mở đúng màn chat → không có thông báo; app mở ở màn khác → không có thông báo hệ thống, badge tăng.
- [ ] Đăng xuất → không nhận nữa.
- [ ] Ở `AUTH_MODE=dev` gateway chạy bình thường, không gọi Firebase (bản giả).
- [ ] Không có key / file service account mới nào trong repo.
- [ ] `scripts/test-all.ps1` xanh, `flutter analyze` sạch; docs cập nhật.
- [ ] Không thử được trên máy thật → ghi rõ trong báo cáo, kèm việc hung cần làm.

## 8. Ngoài phạm vi
Thông báo trên web / iOS; thông báo cho việc khác (báo giá, thanh toán…); cài đặt tắt thông báo theo cuộc; âm thanh riêng.

# Kế hoạch: Nhắn tin thợ ↔ khách, phần 2 (ghi âm, gửi file, trả lời trích dẫn)

- Mã nghiệp vụ: E7 · Nhánh: `feature/E7b-chat-voice-files-reply` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md). Quyết định gốc: [ADR-0015](../../04-decisions/0015-direct-chat-postgres-websocket.md).
- **E7a đã merge vào `main` (19/12/2026).** Không sửa `features/direct_chat/data/chat_socket.dart` (realtime đã xong). Tạo nhánh từ `main` mới nhất. Kế hoạch này viết
  theo cấu trúc mà [`E7a-chat-core.md`](E7a-chat-core.md) yêu cầu; code E7a thực tế khác (tên file, tên class, route)
  → dừng, hỏi.
- **Bước [1] (gateway) AI kiến trúc đã làm xong trên nhánh này (commit e679558).** AI code: `git pull` nhánh
  `feature/E7b-chat-voice-files-reply` rồi làm [2], [3], [4]; **không sửa `services/gateway`**. Cách gọi API: mục "Bước [1]"
  trong `docs/ai-handoff/reports/E7b-chat-voice-files-reply.md`.
- Được phép thêm thư viện: Flutter `record` (ghi âm, có web), `just_audio` (phát, có web), `path_provider` (thư mục tạm
  khi ghi âm trên điện thoại). Gói khác → hỏi.

## 1. Mục tiêu (người dùng thấy gì)
1. **Ghi âm**: ô nhập rỗng thì nút gửi đổi thành **nút mic**. **Giữ** để ghi (rung nhẹ khi bắt đầu trên điện thoại), thả
   ra là gửi; đang giữ mà **kéo sang trái** quá 80 px → huỷ. Trong lúc ghi, thanh nhập đổi thành: chấm đỏ nhấp nháy +
   đồng hồ `0:07` + chữ "‹ Kéo để huỷ" (12 `gray77`). Tối đa **3 phút** (tới 3:00 tự dừng và gửi). Ngắn hơn **1 giây** →
   bỏ, toast "Giữ nút để ghi âm". Lần đầu xin quyền micro; bị từ chối → toast "Cần quyền micro để ghi âm".
2. **Tin ghi âm** trong bong bóng (cùng màu bong bóng E7a): nút tròn ▶/⏸, thanh tiến trình kéo được (`Slider` mảnh),
   thời lượng `0:42` (đang phát: thời gian còn lại). Chỉ 1 tin phát cùng lúc (phát tin khác → tin cũ dừng).
3. **Gửi file**: 📎 thêm mục "Tệp" (`file_picker`): pdf, doc, docx, xls, xlsx, ppt, pptx, txt, csv, dwg, dxf, zip,
   **≤ 10 MB** (giới hạn gói Free của Cloudinary cho file thường; ảnh vẫn 10 MB). Quá cỡ / sai loại → toast, không gửi.
   Tin file: thẻ trong bong bóng: ô icon theo loại (PDF đỏ, Word xanh dương, Excel xanh lá, khác xám; 40×40 bo 8) + tên
   file (đậm 14, 2 dòng, …) + dòng phụ `2,4 MB · PDF` (12). Đang tải lên: vòng %. Chạm → xin URL ký → mở bằng
   `url_launcher` (tab mới trên web, app ngoài trên điện thoại).
4. **Trả lời trích dẫn**: vuốt phải bong bóng (≥ 60 px, có icon ↩ hiện dần) **hoặc** giữ lâu → "Trả lời". Trên ô nhập
   hiện thanh trích: vạch dọc primary 3 px + tên người được trả lời (12 đậm primary) + đoạn trích 1 dòng (12 `gray77`;
   ảnh → "[Ảnh]" + thumb 32 bên phải, ghi âm → "[Ghi âm 0:42]", file → "[Tệp] tên") + nút ✕. Tin trả lời có khối trích
   nhỏ ở đầu bong bóng (nền trắng alpha 0.2 trên bong bóng của mình, nền trắng trên bong bóng bên kia, bo 10); chạm khối
   trích → cuộn tới tin gốc và nháy nền 1 lần (tin gốc chưa tải → tải lùi tới khi có, tối đa 5 trang, không có thì toast
   "Tin gốc quá cũ").
5. Danh sách (thợ: thẻ khách; khách: tab Tin nhắn) xem trước: "[Ghi âm]", "[Tệp] tên".

## 2. Phạm vi
Được sửa: `services/gateway/src/modules/chats/**`, `services/gateway/src/storage/file-storage.ts` (chỉ thêm `resourceType` cho `delete`), `services/gateway/test/chats*.test.ts`,
`apps/mobile/lib/src/common/widgets/chat/**` (thêm `chat_voice_bubble.dart`, `chat_file_tile.dart`, `chat_reply_quote.dart`,
`chat_record_button.dart`; sửa `ChatInputBar` chỉ qua tham số `trailingExtra` / thanh trích phía trên), 
`apps/mobile/lib/src/features/direct_chat/**`, `apps/mobile/pubspec.yaml` + lock, `android/app/src/main/AndroidManifest.xml`
(quyền `RECORD_AUDIO`), `web/` không cần sửa, test Flutter mới, docs + openapi.
Không được sửa: migration (bảng E7a đã có `reply_to_id`, `duration_ms`, `file_name`, kind `audio` / `file`), chat AI,
màn khác.

## 3. Hiện trạng code (sau E7a)
| File | Đang làm gì |
|---|---|
| `services/gateway/src/modules/chats/chats.routes.ts` | `POST /v1/chats/:id/attachments` chỉ nhận ảnh; `POST /v1/chats/:id/messages` chưa nhận `replyToId` |
| `services/gateway/src/storage/file-storage.ts` | `upload(..., { resourceType })`, `originalUrl({ ..., resourceType })` |
| bảng `chat_messages.reply_to_id`, `chat_attachments.{kind,duration_ms,file_name,mime}` | đã có, chưa dùng |
| `apps/mobile/lib/src/common/widgets/chat/chat_input_bar.dart` | `ChatInputBar(trailingExtra:)` chừa chỗ mic |
| `apps/mobile/lib/src/features/direct_chat/presentation/direct_chat_cubit.dart`, `direct_chat_screen.dart` | gửi chữ + ảnh, giữ lâu = "Sao chép" |
| `apps/mobile/lib/src/common/utils/download/save_file{,_stub,_web}.dart` | mẫu import theo nền tảng (web / khác) — dùng y cách này cho đọc file ghi âm |

## 4. Các bước (mỗi bước 1 commit)

### [1] Gateway: nhận ghi âm + file, trả lời
- `POST /v1/chats/:id/attachments` thêm trường form `kind` = `image` (mặc định) | `audio` | `file`, và `durationMs`
  (audio), tên file lấy từ `part.filename` (cắt 200 ký tự, bỏ ký tự điều khiển).
  - `audio`: 1 file / lần, đuôi m4a | mp4 | aac | webm | ogg | mp3 | wav, ≤ 10 MB, upload `resourceType: 'video'`,
    thư mục `handoff/chats/<convId>/audio/`. `duration_ms` lấy theo `duration` Cloudinary trả (giây → ms); không có thì
    dùng `durationMs` app gửi; > 185 000 → xoá file vừa tải (`files.delete`, **phải** truyền `resourceType: 'video'`: thêm tham số tuỳ chọn `resourceType` cho `FileStorage.delete`, Cloudinary `destroy` mặc định chỉ xoá ảnh) và 400 "Ghi âm tối đa 3 phút".
  - `file`: ≤ 5 file / lần, đuôi trong danh sách mục 1, ≤ 10 MB, `resourceType: 'raw'`, `publicId` = `<sha256>.<đuôi>`
    (Cloudinary raw cần đuôi trong public id), thư mục `…/file/`.
  - Kiểm đuôi **và** vài byte đầu cho pdf (`%PDF`), zip/docx/xlsx/pptx (`PK`); sai → 400.
- `POST /v1/chats/:id/messages`: thêm `replyToId?` (phải là tin cùng cuộc, không thì 400). Tin có `audio` thì không kèm
  file khác và không kèm chữ (400). `ChatMessageDto` thêm `replyTo?: { id, senderUid, preview, attachmentKind? , thumbUrl? }`.
- `lastMessage.preview`: "[Ghi âm]", "[Tệp] <tên>".
- `GET /v1/chat-attachments/:id/url`: dùng đúng `resourceType` của file; file thì thêm cờ tải về giữ tên gốc nếu SDK hỗ
  trợ (`attachment: true` trong `private_download_url`), không được thì ghi vào báo cáo.
- Test (`test/chats.test.ts` thêm): audio hợp lệ / > 3 phút bị xoá + 400 / kèm chữ → 400; file pdf hợp lệ, `.exe` → 400,
  pdf giả (không bắt đầu `%PDF`) → 400; reply cùng cuộc được, khác cuộc → 400; preview đúng.

### [2] Thành phần dùng chung: ghi âm, phát, file, trích dẫn
Trong `common/widgets/chat/` (doc comment `E7 [2]`):
- `chat_record_button.dart`: `ChatRecordButton(onRecorded: (RecordedAudio) → void, maxDuration: 3 phút)` + lớp
  `AudioRecorderPort` (interface) để test thay được; bản thật dùng `record`: Android `AudioEncoder.aacLc` (.m4a), web thử
  `opus` (.webm) rồi `aacLc` bằng `isEncoderSupported`. Đọc bytes sau khi dừng: import theo nền tảng
  (`recorded_audio_io.dart` dùng `File(path).readAsBytes()` + `path_provider` thư mục tạm, xoá file sau khi đọc;
  `recorded_audio_web.dart` tải blob URL bằng `package:web`), như `common/utils/download/save_file.dart` + `_stub` + `_web`.
- `chat_voice_bubble.dart`: `ChatVoiceBubble(mine, durationMs, loadUrl: Future<String> Function())` dùng `just_audio`;
  `ChatAudioController` (GetIt singleton) đảm bảo 1 tin phát 1 lúc. Lỗi tải → icon ⚠ + chạm thử lại.
- `chat_file_tile.dart`: `ChatFileTile(mine, fileName, bytes, format, progress?, onTap)`, định dạng cỡ `2,4 MB` / `850 KB`.
- `chat_reply_quote.dart`: `ChatReplyQuote` (khối trích trong bong bóng) + `ChatReplyBar` (thanh trên ô nhập, có ✕).
- Test `test/chat_widgets_voice_file_test.dart`: nút mic giữ < 1 s không gọi `onRecorded`; giữ rồi kéo trái huỷ; đủ
  → gọi 1 lần (recorder giả); `ChatFileTile` hiện "2,4 MB · PDF"; `ChatReplyBar` bấm ✕ gọi `onCancel`.

### [3] Màn chat: gắn ghi âm, file, trả lời
- `ChatInputBar(trailingExtra:)`: rỗng → `ChatRecordButton`, có chữ → nút gửi như cũ.
- 📎 thêm "Tệp". Cubit: `sendAudio`, `sendFiles` (mỗi file 1 tin; hiện ngay với %), `startReply(message)`,
  `cancelReply()`, gửi kèm `replyToId`.
- Vuốt phải để trả lời (`GestureDetector` ngang + `AnimatedSlide`, không dùng gói mới); giữ lâu: "Trả lời", "Sao chép"
  (chỉ tin chữ).
- Chạm khối trích → cuộn tới tin gốc (`Scrollable.ensureVisible` qua `GlobalKey` theo id tin) + nháy nền.
- `AndroidManifest.xml`: `<uses-permission android:name="android.permission.RECORD_AUDIO"/>`.
- Test `test/direct_chat_voice_file_reply_test.dart` (repo + recorder giả): gửi ghi âm hiện bong bóng ghi âm đang gửi →
  ✓; file > 10 MB bị chặn trước khi tải; trả lời: thanh trích hiện, gửi xong thanh mất, tin mới có khối trích.

### [4] Docs + openapi
`business-table.md` E7: trạng thái `wip (thiếu thông báo đẩy)`; `gateway.md`, `mobile.md`, `common/README.md`;
`openapi.yaml` (trường `kind`, `durationMs`, `replyToId`, `replyTo`).

## 5. Test bắt buộc
Như mục 4; `assistant_test.dart` và test E7a không sửa mà xanh. Chạy cuối `scripts/test-all.ps1` 1 lần.

## 6. Docs
Như bước [4].

## 7. Tiêu chí xong
- [ ] Trên Chrome (2 cửa sổ, đăng nhập ảo thợ + khách): ghi âm 5 giây, bên kia nghe được, kéo thanh tua được.
- [ ] Trên Android (nếu có máy / máy ảo): ghi âm .m4a gửi được, web nghe được; ghi âm web (.webm) Android nghe được.
      Không có máy → ghi "chưa thử Android" trong báo cáo.
- [ ] Ghi < 1 s bị bỏ; kéo trái huỷ; tới 3:00 tự gửi.
- [ ] Gửi pdf / xlsx mở được, giữ tên file; file 11 MB bị chặn ở app; `.exe` bị server chặn.
- [ ] Trả lời bằng vuốt và bằng giữ lâu; chạm trích nhảy tới tin gốc.
- [ ] Xem trước ở danh sách đúng "[Ghi âm]" / "[Tệp] tên".
- [ ] `scripts/test-all.ps1` xanh, `flutter analyze` sạch; docs + openapi cập nhật.

## 8. Ngoài phạm vi
Thông báo đẩy (E7c); sửa / thu hồi; dạng sóng âm thanh (waveform); chuyển giọng nói thành chữ; xem trước nội dung PDF
trong app; iOS.

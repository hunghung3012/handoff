# Báo cáo: E7b-chat-voice-files-reply
Nhánh: `feature/E7b-chat-voice-files-reply` (chưa merge) · Base: `2f5d098`

## Bước [1] (AI kiến trúc)
- [1] `e679558` feat(E7): [1] gateway nhận ghi âm, tệp và trả lời trích dẫn

### Cách gọi (cho bước [2]–[3])
- `POST /v1/chats/:id/attachments` multipart, trường form `kind` = `image` (mặc định) | `audio` | `file`, trường `file`
  (tên file phải có **đuôi đúng**: server kiểm đuôi + byte đầu).
  - `audio`: đúng 1 file, đuôi m4a | mp4 | aac | webm | ogg | mp3 | wav, ≤ 10 MB, gửi kèm `durationMs` (app đo; Cloudinary
    đo được thì server dùng số của Cloudinary). > 185 000 ms → 400 "Ghi âm tối đa 3 phút".
  - `file`: ≤ 5 file / lần, đuôi pdf doc docx xls xlsx ppt pptx txt csv dwg dxf zip, ≤ 10 MB. Lỗi → 400 có câu tiếng Việt
    để hiện toast.
  - Trả `items[]`: `{ id, kind, format, bytes, durationMs?, fileName?, mime? }` (ảnh thêm `thumbUrl`).
- `POST /v1/chats/:id/messages` thêm `replyToId?` (tin cùng cuộc). Tin ghi âm: chỉ 1 attachment audio, **không** kèm chữ.
- Tin trả về (HTTP và sự kiện `message.new`) có thêm `replyTo?: { id, senderUid, preview, attachmentKind?, thumbUrl? }`;
  có cả khi tin gốc nằm ngoài trang đang tải.
- `lastMessage.preview`: "[Ghi âm]", "[Tệp] <tên>", "[n tệp]".
- `GET /v1/chat-attachments/:id/url`: ghi âm → URL phát được (âm thanh, có hạn 1 giờ); tệp → URL tải về.
  Thử Cloudinary thật: wav 200 `audio/wav`, pdf 200 `application/pdf` + `attachment`; tên tải về là `file.pdf` (không giữ
  tên gốc, app tự hiện `fileName`).

### Test
- `test/chats-files.test.ts` (5). `pnpm test` 163 xanh, `pnpm test:pg` 164 xanh, typecheck sạch.
- Thử tay với Cloudinary thật: tải ghi âm (video) + pdf (raw), mở URL ký, xoá đúng loại (sau xoá 404).

### Lệch kế hoạch
- Thêm `StoredFile.durationS`, `originalUrl({ attachment })`, `delete(publicId, resourceType)` trong `file-storage.ts`.
- FakeStorage trả `format: ''` cho tệp không phải ảnh (giống Cloudinary raw).

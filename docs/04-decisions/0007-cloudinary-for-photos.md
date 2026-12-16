# ADR-0007: Ảnh lưu trên Cloudinary, metadata ở PostgreSQL

- Trạng thái: Đã chốt (2026-12-12). Thay cho Firebase Storage trong thiết kế ban đầu.

## Bối cảnh
Ảnh đo phòng (HEIC/JPG 1–8 MB), ảnh khảo sát, tiến độ, bàn giao cần lưu lâu dài, xem được trên app
và tải lại cho vision (MoGe-2) đo. Không lưu trên ổ đĩa server (hung chốt). Trước đó app gửi ảnh base64
thẳng tới vision và không lưu lại.

## Quyết định
- Ảnh lưu ở **Cloudinary**, `type: authenticated` (không ai xem được nếu không có URL ký), thư mục
  `handoff/projects/<projectId>/<kind>/`, `kind` ∈ `measure | survey | progress | handover | preview | payment`,
  `public_id` = sha256 nội dung.
- **Metadata** ở Postgres bảng `app.photos` (dự án, phòng, loại, kích thước, định dạng, sha256, người tải,
  thời điểm chụp, có marker). `UNIQUE (project_id, sha256)`: tải lại cùng ảnh trả ảnh cũ.
- Gateway là nơi duy nhất nói chuyện với Cloudinary (upload ký bằng API secret ở server, app không giữ key):
  - `POST /v1/projects/{id}/photos` (multipart), `GET /v1/projects/{id}/photos`, `GET /v1/photos/{id}/url`.
  - Ảnh gốc: `private_download_url` hết hạn sau 1 giờ (vision: 30 phút). Ảnh thu nhỏ: URL ký
    `c_fill,w_400,h_400,g_auto`, JPEG (không hết hạn nhưng không đoán được).
  - Quyền: thợ chủ dự án / khách đã chấp nhận lời mời. Ảnh đo/khảo sát/tiến độ chỉ thợ tải.
- Vision nhận URL ký của ảnh gốc, tự tải về (giới hạn 50 MB, 60 s) rồi đo. Số đo lưu `photoIds`.
- Code qua interface `FileStorage` (`services/gateway/src/storage/file-storage.ts`):
  `CloudinaryStorage` (thật) và `FakeStorage` (RAM, test/CI, máy chưa cấu hình 3 biến `CLOUDINARY_*`).

## Hệ quả
- Key Cloudinary ở `services/gateway/.env` + `.secrets/LOCAL_CREDENTIALS.md`, không commit.
- Gói Free của Cloudinary đủ cho đồ án; ảnh test e2e nằm trong thư mục dự án test, xoá được bằng Media Library.
- Bản ghi khác gắn ảnh bằng **id ảnh** (không lưu chuỗi ảnh): số đo `photoIds`, tiến độ F1 `photoIds` (kind `progress`),
  punch list H1 `photoId` / `fixPhotoId` (kind `handover`, ảnh đã sửa nhận cả `progress`), xem trước C3 (kind `preview`,
  hệ thống tạo). Gateway kiểm ảnh thuộc dự án + đúng loại (`photosService.attach`), trả `{ id, thumbUrl, url, expiresAt }`.
  ảnh chuyển khoản G2 `proofPhotoIds` (kind `payment`, khách hoặc thợ tải), ảnh phát sinh F3 `photoIds` (kind
  `survey` | `progress`). Cột chuỗi cũ đổi tên `legacy_*` (migration 0010, 0012), chỉ đọc.
- Chưa làm: đọc EXIF thời điểm chụp ở server, ghi `has_marker` từ kết quả vision, xoá ảnh khi xoá dự án.

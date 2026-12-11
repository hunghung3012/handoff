# ADR-0006: PostgreSQL cho dữ liệu nghiệp vụ và danh mục, Firebase chỉ Auth/FCM

- Trạng thái: Đã chốt (2026-12-12). Thay thế phần "Firestore lưu dữ liệu" của kiến trúc ban đầu
  (architecture.md, data-model.md, ADR-0001 mục job dài).

## Bối cảnh
Thiết kế ban đầu lưu mọi thứ trong Firestore. Khi làm hết luồng (báo giá → hợp đồng → đợt thanh toán →
phát sinh → nghiệm thu) thì thấy:
- Nhiều bước phải **cùng thành công hoặc cùng không** (khách duyệt báo giá = khoá snapshot + dự án sang
  `contracted` + ghi hợp đồng + sinh đợt thanh toán). Transaction Firestore giới hạn và khó test.
- Dữ liệu quan hệ chặt (khách – dự án – phòng – số đo – dự toán – báo giá – đợt – phát sinh): cần khoá ngoại,
  ràng buộc (`CHECK` trạng thái, tiền ≥ 0, `UNIQUE (project_id, version)`).
- Định mức thật (TT 12/2021: hàng nghìn mã × hao phí) + bảng giá theo tỉnh/quý là dữ liệu bảng, cần lọc/nối.
- Báo cáo đồ án (doanh thu, công nợ, tiến độ) viết bằng SQL, vẽ được ERD.

## Quyết định
- **PostgreSQL 17** là CSDL chính. Một database `handoff`:
  - schema `app`: dữ liệu nghiệp vụ, **chỉ gateway ghi** (luật 2 AGENTS.md giữ nguyên).
  - schema `catalog`: định mức, bảng giá, vật liệu; estimator đọc, script nhập dữ liệu ghi.
- Gateway: Kysely + `pg`, migration có version trong `services/gateway/src/store/pg/migrations.ts`
  (bảng `app._migrations`), tự chạy khi khởi động; `pnpm db:migrate` chạy tay.
- Service dùng interface `Store` (repository) như trước; thêm `Store.transaction(fn)`. Các bước nhiều bảng
  (duyệt báo giá, duyệt phát sinh, cập nhật tiến độ, bàn giao, đóng dự án) chạy trong transaction.
- `STORAGE_MODE`: `postgres` (máy dev chính, production), `file` / `memory` (máy chưa có Postgres, test, CI).
  Cùng bộ test gateway chạy trên cả hai: `pnpm test` (RAM) và `pnpm test:pg` (mỗi app 1 schema tạm, xoá khi xong).
- Kiểu dữ liệu: tiền `bigint` (đồng), khối lượng/kích thước `numeric` (đọc ra chuỗi decimal), thời gian `timestamptz`,
  phần lồng nhau ít truy vấn (snapshot báo giá, điều khoản, kết quả dự toán) `jsonb`.
- Firebase còn: Auth (A1, A4), FCM (thông báo). Ảnh: xem ADR-0007.

## Hệ quả
- Cần cài Postgres trên máy dev: `docs/setup/local-environment.md`. CI vẫn chạy `memory` (chưa cần service DB).
- `firestore-store.ts` và `infra/firebase/firestore.rules` không còn là đích; giữ file cho tới khi xoá hẳn.
- Phân quyền đọc vẫn ở gateway (thợ chủ / khách đã chấp nhận), không dựa vào Firestore rules.
- Dữ liệu `STORAGE_MODE=file` cũ chuyển sang bằng `pnpm db:import-json` (giữ id).

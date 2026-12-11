# Kiến trúc

## Thành phần

| Phần | Công nghệ | Trách nhiệm | Không được làm |
|---|---|---|---|
| `apps/mobile` | Flutter 3.41, Cubit, Dio, GetIt, go_router | UI, state màn hình, gọi gateway | Tính tiền, đổi trạng thái tự ý, giữ secret |
| `services/gateway` | Node 20+, TypeScript, Fastify, Zod, firebase-admin | Auth, phân quyền, CRUD, máy trạng thái, lời mời, gọi service Python, FCM | Tính tiền, chạy model AI |
| `services/estimator` | Python 3.11+, FastAPI, Pydantic, Decimal | BOQ, định mức, đơn giá, khoảng giá, markup, chênh lệch phát sinh | Lưu trạng thái nghiệp vụ |
| `services/vision` | Python 3.11+, FastAPI, (MoGe-2, OpenCV) | Đo phòng, retexture | Lưu trạng thái nghiệp vụ |
| Firebase | Auth, Firestore, Storage, FCM | Danh tính, dữ liệu, ảnh, thông báo | |

## Luồng gọi

```
Flutter ──(Bearer Firebase ID token)──► gateway ──(X-Internal-Key)──► estimator / vision
                                          │
                                          └──► Firestore (qua repository)
```

- Job dài (đo phòng, retexture): gateway tạo job, gọi vision, vision trả kết quả; gateway ghi Firestore với trạng thái `processing → awaiting_confirmation`. App nghe Firestore hoặc poll.
- Lỗi service Python không làm sập gateway: trả `502 UPSTREAM_ERROR` có `requestId`.

## Chế độ chạy

| Biến | Giá trị | Ý nghĩa |
|---|---|---|
| `AUTH_MODE` | `dev` / `firebase` | `dev`: đọc header `X-Dev-User: uid:role[:phone][:email]` |
| `STORAGE_MODE` | `memory` / `firestore` | `memory`: dữ liệu trong RAM, mất khi tắt |

Dev mặc định `dev` + `memory` nên **không cần Firebase vẫn chạy được**.

## Mở rộng
- Thêm service Python mới: copy `services/estimator` làm mẫu, thêm URL vào `services/gateway/src/config.ts`, thêm client trong `src/clients/`.
- Thêm module gateway: copy `src/modules/clients/` (gồm `*.schema.ts`, `*.service.ts`, `*.routes.ts`, test).
- Thêm feature Flutter: copy `lib/src/features/clients/`.

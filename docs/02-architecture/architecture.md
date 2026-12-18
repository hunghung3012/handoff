# Kiến trúc

## Thành phần

| Phần | Công nghệ | Trách nhiệm | Không được làm |
|---|---|---|---|
| `apps/mobile` | Flutter 3.41, Cubit, Dio, GetIt, go_router | UI, state màn hình, gọi gateway | Tính tiền, đổi trạng thái tự ý, giữ secret |
| `services/gateway` | Node 20+, TypeScript, Fastify, Zod, firebase-admin | Auth, phân quyền, CRUD, máy trạng thái, lời mời, gọi service Python, FCM, WebSocket chat | Tính tiền, chạy model AI |
| `services/estimator` | Python 3.11+, FastAPI, Pydantic, Decimal | BOQ, định mức, đơn giá, khoảng giá, markup, chênh lệch phát sinh | Lưu trạng thái nghiệp vụ |
| `services/vision` | Python 3.11+, FastAPI, (MoGe-2, OpenCV) | Đo phòng, retexture | Lưu trạng thái nghiệp vụ |
| `services/assistant` | Python 3.11+, FastAPI, LLM (Gemini, thay được) | Trợ lý gợi ý vật liệu C5 (ADR-0010) | Lưu trạng thái, ra số tiền, giữ key trong app |
| PostgreSQL 17 | schema `app` (gateway ghi), `catalog` (estimator đọc) | Dữ liệu nghiệp vụ, định mức, bảng giá (ADR-0006) | |
| Cloudinary | ảnh `authenticated`, URL ký | Ảnh dự án (ADR-0007); chỉ gateway upload | |
| Firebase | Auth, FCM | Danh tính, thông báo | Lưu dữ liệu nghiệp vụ |

## Luồng gọi

```
Flutter ──(Bearer Firebase ID token)──► gateway ──(X-Internal-Key)──► estimator / vision
                                          │
                                          └──► PostgreSQL (qua interface Store, transaction)
```

- Job dài (đo phòng, retexture): gateway tạo job, gọi vision, vision trả kết quả; gateway ghi DB với trạng thái `processing → awaiting_confirmation`. App hỏi lại định kỳ (poll).
- Chat E7a: app gửi tin qua HTTP tới gateway, nhận sự kiện qua `/v1/chats/ws`. Khi mất kết nối, màn chat hỏi tin mới mỗi 5 giây.
- Lỗi service Python không làm sập gateway: trả `502 UPSTREAM_ERROR` có `requestId`.

## Chế độ chạy

| Biến | Giá trị | Ý nghĩa |
|---|---|---|
| `AUTH_MODE` | `dev` / `firebase` | `dev`: đọc header `X-Dev-User: uid:role[:phone][:email]` |
| `STORAGE_MODE` | `postgres` / `file` / `memory` | `postgres`: CSDL chính; `file`: JSON `.data/db.json`; `memory`: RAM (test) |

Không cần Firebase vẫn chạy được (`AUTH_MODE=dev`). Cài Postgres: `docs/setup/local-environment.md`.

## Mở rộng
- Thêm service Python mới: copy `services/estimator` làm mẫu, thêm URL vào `services/gateway/src/config.ts`, thêm client trong `src/clients/`.
- Thêm module gateway: copy `src/modules/clients/` (gồm `*.schema.ts`, `*.service.ts`, `*.routes.ts`, test).
- Thêm feature Flutter: copy `lib/src/features/clients/`.

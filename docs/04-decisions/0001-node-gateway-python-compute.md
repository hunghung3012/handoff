# ADR-0001: Node.js gateway + Python cho xử lý phức tạp

- Trạng thái: Đã chốt (2026-12-10, hung)

## Bối cảnh
Cần backend cho app Flutter. AI đo phòng (MoGe-2), retexture, và engine định mức là Python. Nghiệp vụ CRUD, auth, thông báo hợp với Node.

## Quyết định
Node.js (TypeScript) là khung chung, cổng duy nhất app gọi. Cần API phức tạp thì viết bằng Python FastAPI, chỉ Node gọi.

## Hệ quả
- Hai ngôn ngữ backend → cần hợp đồng API rõ (`packages/api-contracts`).
- Service Python chạy mạng nội bộ, có `X-Internal-Key`.
- Job dài ghi kết quả vào Firestore, không giữ request.

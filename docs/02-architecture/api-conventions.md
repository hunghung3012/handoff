# Quy ước API

- Hợp đồng: [`packages/api-contracts/openapi.yaml`](../../packages/api-contracts/openapi.yaml). Sửa API thì sửa file này cùng commit.
- Gateway: tiền tố `/v1`, JSON, `camelCase`. Service Python: không tiền tố, `snake_case`.
- Lỗi luôn có dạng:
  ```json
  { "error": { "code": "INVALID_TRANSITION", "message": "...", "requestId": "..." } }
  ```
- Mã lỗi chung: `VALIDATION_ERROR` 400, `UNAUTHORIZED` 401, `FORBIDDEN` 403, `NOT_FOUND` 404,
  `CONFLICT` 409, `INVALID_TRANSITION` 409, `PAYLOAD_TOO_LARGE` 413, `RATE_LIMITED` 429, `UPSTREAM_ERROR` 502.
  Lỗi request do Fastify chặn (sai content-type 415, JSON hỏng 400) giữ mã HTTP gốc, code `VALIDATION_ERROR`.
- Tiền trong JSON: số nguyên đồng (`amountVnd`). Khối lượng: chuỗi decimal.
- Phân trang: `?limit=&cursor=`, trả `{ items, nextCursor }`.

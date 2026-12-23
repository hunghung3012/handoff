# Test API nhanh (Swagger, Postman, newman)

Chỉ dùng ở máy dev. Production không có trang tài liệu: gateway chạy `AUTH_MODE=firebase` + `ALLOW_DEV_LOGIN=false`,
nên `/v1/docs` và `/v1/openapi.json` trả 404.

## Link
| Dịch vụ | Swagger UI | OpenAPI (Postman import được) |
|---|---|---|
| gateway (app gọi), cổng 8080 | http://localhost:8080/v1/docs | http://localhost:8080/v1/openapi.json |
| assistant (FastAPI), cổng 8003 | http://localhost:8003/docs | http://localhost:8003/openapi.json |
| estimator (FastAPI), cổng 8001 | http://localhost:8001/docs | http://localhost:8001/openapi.json |

Gateway:
- Danh sách đường dẫn tự sinh từ route đã đăng ký, route mới tự có mặt.
- Thân request mẫu mới khai cho các luồng AI, ở `BODIES` trong
  `services/gateway/src/modules/api-docs/api-docs.routes.ts`. Schema lấy thẳng từ zod.
- Cờ `API_DOCS` có 3 giá trị:
  - `auto` (mặc định): bật khi đăng nhập ảo được phép;
  - `true`: luôn bật;
  - `false`: luôn tắt.

## Đăng nhập (lấy "token")
- **Dev**: không cần token. Gửi header `X-Dev-User: uid:role[:phone][:email]`, vd. `tho1:contractor` (thợ),
  `kh1:client` (khách), `ad1:admin`. Collection tự thêm header này từ biến `{{devUser}}`.
- **Firebase** (`AUTH_MODE=firebase`):
  1. Đăng nhập app (web hoặc điện thoại).
  2. Lấy Firebase ID token. Trên Flutter web: DevTools → Network → một request `/v1/...` → header `Authorization`,
     bỏ chữ `Bearer `.
  3. Dán vào biến `{{token}}` của environment. Có `token` thì collection gửi `Authorization: Bearer {{token}}` thay
     cho `X-Dev-User`. Token hết hạn sau khoảng 1 giờ.
- **assistant**: header `X-Internal-Key: {{internalKey}}`. Máy dev để trống `INTERNAL_KEY` thì không cần.

Không lưu token hay key thật vào file trong repo. Biến `token` / `internalKey` trong environment là kiểu secret và
để trống.

## Postman
1. Import 2 file trong `docs/api/postman/`:
   - `handoff-ai.postman_collection.json`
   - `handoff-local.postman_environment.json`
2. Chọn environment **Handoff local**. Đổi `baseUrl` / `assistantUrl` nếu chạy cổng khác.
3. Bước tải file dùng đường dẫn tương đối `data/samples/material-import/...`. Đặt Settings → General → Working
   directory là thư mục gốc repo, hoặc chọn lại file trong tab Body.
4. Chạy cả folder bằng Runner, hoặc từng request. Script Tests tự lưu `importId`, `fileId`, `projectId`,
   `conversationId` vào environment.

Các folder:
| Folder | Nội dung |
|---|---|
| 0. Kiểm tra | health, chế độ đăng nhập, `/v1/me`, openapi.json |
| 1. AI nhập vật liệu (C6) | Theo thứ tự: <br>1. tạo phiên rỗng <br>2. hỏi khi chưa có file <br>3. hỏi ngoài phạm vi (phải bị từ chối) <br>4. tải 2 file multipart <br>5. tự chờ đọc file + lượt AI (lặp 3 s, tối đa 2 phút) <br>6. list file, xem 1 file, source <br>7. trả lời AI <br>8. phiên open / done <br>9. xoá phiên |
| 2. Chat AI dự toán (C5) | lấy `projectId` (dự án đầu tiên nếu biến trống), tạo cuộc chat, nhắn, nhắn ngoài phạm vi, xem cuộc, list cuộc |
| 3. Assistant trực tiếp | `/health`, `/chat`, `/chat/stream` (NDJSON), `/material-import/chat` |
| 9. Tuỳ chọn (ghi dữ liệu thật) | nhập vật liệu vào tài khoản (commit), chốt gửi khách (finalize). Không chạy mặc định. |

Sửa collection: sửa `docs/api/postman/build_collection.py`, chạy `python docs/api/postman/build_collection.py` để
sinh lại 2 file JSON.

## newman (chạy bằng dòng lệnh)
Bật stack trước (`scripts/dev.ps1`). Chạy từ thư mục gốc repo:

```powershell
npx -y newman run docs/api/postman/handoff-ai.postman_collection.json -e docs/api/postman/handoff-local.postman_environment.json --working-dir . --folder "0. Kiểm tra" --folder "1. AI nhập vật liệu (C6)" --folder "2. Chat AI dự toán (C5)" --folder "3. Assistant trực tiếp" --timeout-request 300000
```

Đổi cổng: thêm `--env-var baseUrl=http://localhost:8090 --env-var assistantUrl=http://localhost:8013`.
Thêm `--env-var projectId=<id>` để chat trên đúng dự án.

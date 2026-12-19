# Môi trường máy dev (Windows)

Những gì đã cài trên máy dev chính và cách cài lại trên máy mới. **Không có mật khẩu ở đây**:
mật khẩu, key nằm ở `.secrets/LOCAL_CREDENTIALS.md` (đã gitignore, chỉ có trên máy) và trong các file `.env`.

## Công cụ

| Công cụ | Phiên bản | Cài thế nào |
|---|---|---|
| Node.js | 22.14 (firebase-admin muốn ≥ 24.12, nên nâng) | nodejs.org |
| pnpm | 12.x | `npm i -g pnpm` (corepack đi kèm Node 22.14 không chạy được pnpm 12, `corepack enable` cần admin) |
| Python | 3.11 | python.org |
| uv | 0.13 | `python -m pip install --user uv`, thêm `%APPDATA%\Python\Python311\Scripts` vào PATH của user |
| Flutter | 3.41 | docs.flutter.dev |
| PostgreSQL | 17.9 | bản zip chính thức (xem dưới), không cần quyền admin |
| Git | 2.41 | git-scm.com |

## PostgreSQL

Cài bằng **bản zip binaries** của EDB (bản chính thức cho Windows), không dùng installer vì installer cần
quyền admin và tạo dịch vụ Windows. Mặc định theo hướng dẫn chính thức: cổng `5432`, superuser `postgres`,
mã hoá `UTF8`, xác thực `scram-sha-256`.

```powershell
# 1. Tải + giải nén (≈ 330 MB) vào D:\GraduationProject\DATN\tools\pgsql
Invoke-WebRequest https://get.enterprisedb.com/postgresql/postgresql-17.9-1-windows-x64-binaries.zip -OutFile pg.zip
Expand-Archive pg.zip -DestinationPath D:\GraduationProject\DATN\tools
# 2. Khởi tạo dữ liệu (pw.txt chứa mật khẩu superuser, xoá sau khi chạy)
D:\GraduationProject\DATN\tools\pgsql\bin\initdb.exe -D D:\GraduationProject\DATN\tools\pgdata -U postgres --pwfile=pw.txt -E UTF8 --locale=C --auth=scram-sha-256
# 3. Bật
./scripts/db.ps1 start
# 4. Tạo user + database của app (psql với user postgres)
#    CREATE ROLE handoff LOGIN PASSWORD '...'; CREATE DATABASE handoff OWNER handoff ENCODING 'UTF8';
```

- Bật/tắt: `./scripts/db.ps1 start | stop | status`. Đường dẫn của máy ghi trong `.secrets/local.env`:
  `PG_HOME=...\tools\pgsql`, `PG_DATA=...\tools\pgdata` (hoặc đặt biến môi trường cùng tên).
  `./scripts/dev.ps1` tự bật nếu chưa chạy.
- Tự bật khi đăng nhập Windows: `%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\handoff-postgres.vbs`
  (chạy `pg_ctl start` ẩn).
- pgAdmin 4 có sẵn trong bản zip: `tools\pgsql\pgAdmin 4\runtime\pgAdmin4.exe`.
- Log: `tools\pgdata\postgresql.log`.

Kết nối của app: biến `DATABASE_URL` trong `services/gateway/.env` và `services/estimator/.env`
(`postgresql://handoff:<mật khẩu>@localhost:5432/handoff`), `STORAGE_MODE=postgres` trong `services/gateway/.env`.
Bảng do migration tạo (ADR-0006): `cd services/gateway; pnpm db:migrate`.
Chuyển dữ liệu từ `.data/db.json` cũ: `pnpm db:import-json`.

## Cloudinary (ảnh, ADR-0007)
Tài khoản Cloudinary (gói Free), API key tên `handoff`. Ba biến `CLOUDINARY_CLOUD_NAME`, `CLOUDINARY_API_KEY`,
`CLOUDINARY_API_SECRET` trong `services/gateway/.env` (giá trị ở `.secrets/LOCAL_CREDENTIALS.md`).
Thiếu biến nào thì gateway dùng FakeStorage (ảnh trong RAM, mất khi tắt). Máy mới: Cloudinary Console →
Settings → API Keys → tạo key, chép 3 giá trị vào `.env`.
Kiểm tra: `cd services/gateway; pnpm smoke:cloudinary <ảnh>` (tải vào thư mục `handoff/test`, in URL ký 1 giờ).

## Catalog định mức + giá (estimator)
`CATALOG_SOURCE=db` trong `services/estimator/.env`. Nhập lại: xem `docs/03-services/estimator.md#catalog`.
File nguồn (không lên git): `data/raw/prices/ha-noi-2026q3/*.pdf`, parquet CWICR ở `D:\GraduationProject\DATN\tham_khao\cwicr`.

## Bản đồ (ADR-0008)
- Server: `MAPBOX_TOKEN` trong `services/gateway/.env` (token bí mật hoặc công khai) → geocoding Mapbox.
- App: `--dart-define MAPBOX_PUBLIC_TOKEN=pk...` (token công khai, giới hạn URL `http://localhost:*` trong Mapbox).
  `./scripts/dev.ps1` đọc biến môi trường `MAPBOX_PUBLIC_TOKEN`, hoặc dòng `MAPBOX_PUBLIC_TOKEN=pk...` trong
  `.secrets/local.env` (gitignored; biến môi trường được ưu tiên).
- Bản đồ nhỏ trong thẻ địa chỉ (chi tiết dự án, hồ sơ) tắt mặc định, chỉ màn chọn vị trí có bản đồ; bật lại:
  `MAP_PREVIEW=true` trong `.secrets/local.env`. Mạng máy dev tải ảnh nền Mapbox rất chậm (2,5–9 s mỗi ô, đo 16/12/2026).
- Chưa có token: OSM (chỉ dev). Mạng máy dev chính chặn DNS `openstreetmap.org` → không có ảnh nền / địa chỉ.

## Trợ lý AI (C5, ADR-0016)
`.secrets/local.env` cần `LLM_GATEWAY_API_KEY` và `LLM_GATEWAY_BASE_URL` (key + base URL cổng LLM kiểu OpenAI);
`scripts/dev.ps1` nạp thành biến môi trường cho assistant. Model chọn bằng `LLM_MODEL` trong `services/assistant/.env`.
Dự phòng Gemini: `GEMINI_API_KEY` cùng file, `LLM_PROVIDER=gemini`.

## Tìm cửa hàng (C7, ADR-0014)
`SERPER_API_KEY=...` (lấy ở serper.dev → API Key) trong `.secrets/local.env` (dev.ps1 nạp thành biến môi trường cho
gateway) hoặc `services/gateway/.env`. Thiếu key: tab Cửa hàng báo "thiếu SERPER_API_KEY". Từ khoá mặc định:
`data/shop-search/keywords.json`.

## Chuyển khoản SePay (G4, ADR-0011)
Tài khoản nhận + secret webhook trong `services/gateway/.env`, tên miền ngrok `NGROK_DOMAIN` trong `.secrets/local.env`.
Mỗi lần bật máy: `./scripts/dev.ps1 -Tunnel`. Cài lần đầu, payload mẫu, sự cố: [sepay-webhook.md](sepay-webhook.md).

## Kiểm tra nhanh

```powershell
./scripts/db.ps1 status
cd services/gateway; pnpm test:pg     # cả bộ test gateway trên Postgres (schema tạm, tự xoá)
```

## Sự cố thường gặp

**localhost:5173 trắng trơn** (thấy thanh tải của Flutter rồi trắng, console không có "Starting application from
main method"): cửa sổ `flutter web :5173` đang phục vụ bản biên dịch hỏng. Hay gặp khi chạy `flutter build web`
(hoặc `flutter clean`) trong `apps/mobile` lúc dev server đang chạy — hai bên dùng chung `.dart_tool/`.
Cách xử lý: đóng cửa sổ `flutter web :5173` rồi chạy lại `./scripts/dev.ps1` (hoặc chỉ lệnh `flutter run -d web-server …`
trong cửa sổ đó), đợi biên dịch xong rồi Ctrl+Shift+R. Muốn đo bản release thì tắt dev server trước khi build.
Bản debug tải ~820 file JS nên mở lần đầu mất ~10 giây là bình thường.

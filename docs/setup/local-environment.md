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
| Graphify | 0.9.132 | plugin Claude Code, xem dưới; các AI khác gọi qua `uvx`, không cần cài |

## Graphify (biểu đồ code cho AI)

[Graphify](https://github.com/Graphify-Labs/graphify) phân tích code ngay trên máy (tree-sitter, không gọi AI). Cách dùng: AGENTS.md mục 3.1.

```powershell
claude plugin marketplace add Graphify-Labs/graphify
claude plugin install graphify@graphify
uvx --from "graphifyy[sql]==0.9.132" graphify update .     # dựng biểu đồ ở gốc repo
```

Plugin gắn hook nhắc Claude tra biểu đồ trước mỗi lần đọc/tìm file (thêm khoảng 1 giây mỗi lần) và một MCP server chạy trên máy.
Tắt: `claude plugin disable graphify@graphify`. Nâng phiên bản plugin thì sửa số phiên bản ở đây và trong AGENTS.md.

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

## Trợ lý AI (C5, C6)

Nếu chưa có `services/assistant/.env`, tạo file từ [mẫu](../../services/assistant/.env.example).
Mẫu giữ `LLM_PROVIDER=gateway` và `LLM_MODEL=deepseek-v4.1-flash` để chạy trên máy không cài Codex
([ADR-0016](../04-decisions/0016-llm-gateway-openai-compatible.md)).

Khi dùng gateway làm nhà cung cấp chính hoặc dự phòng, đặt `LLM_GATEWAY_API_KEY` và `LLM_GATEWAY_BASE_URL`
trong `.secrets/local.env`. Script `./scripts/dev.ps1` nạp các biến này khi khởi động. Biến môi trường đã đặt
sẵn có ưu tiên cao hơn file. Nếu chọn Gemini, đặt `GEMINI_API_KEY` trong cùng file bí mật và chọn
`LLM_PROVIDER=gemini`, `LLM_MODEL=gemini-3.5-flash-lite` trong `services/assistant/.env`.

### Cockpit hằng ngày trên máy hung

Theo [ADR-0019](../04-decisions/0019-cockpit-and-ai-bridge.md), mở Cockpit trên máy dev và đặt
`COCKPIT_API_KEY` trong `.secrets/local.env` ở gốc repo. Giữ cả hai biến của gateway ở trên để dự phòng.
Trong `services/assistant/.env`, thay dòng `LLM_PROVIDER` hiện có và kiểm tra các giá trị sau.

```dotenv
LLM_PROVIDER=cockpit
COCKPIT_BASE_URL=http://localhost:63888/v1
COCKPIT_MODEL=gpt-6.3-astra
COCKPIT_TIMEOUT_S=60
LLM_FALLBACK_PROVIDER=gateway
LLM_FALLBACK_MODEL=deepseek-v4.1-flash
```

Chạy `./scripts/dev.ps1` từ gốc repo. C5 và C6 dùng Cockpit. Nếu Cockpit lỗi, hết lượt hoặc quá giờ,
assistant chuyển thẳng sang DeepSeek trong cùng lượt. Khi bật dự phòng, assistant cần đủ khoá và URL
của gateway ngay lúc tạo provider. Để tắt dự phòng, đặt `LLM_FALLBACK_PROVIDER=none`.

### Bật bridge khi cần

1. Hoàn thành bước 1 ở [phần Codex CLI](#codex-cli-trên-máy-dev). Đặt cùng `INTERNAL_KEY` cho assistant
   và [ai-bridge](../03-services/ai-bridge.md) qua biến môi trường hoặc file `.env` của từng service
   ([mẫu bridge](../../services/ai-bridge/.env.example)).
2. Trong `services/assistant/.env`, đổi sang `LLM_PROVIDER=bridge`. Giữ `AI_BRIDGE_BASE_URL=http://localhost:8004/v1`
   và `AI_BRIDGE_MODEL=gpt-6.3-astra` nếu bridge dùng cấu hình mặc định.
3. Từ gốc repo chạy `./scripts/dev.ps1 -Bridge`. Cờ này chỉ mở thêm cửa sổ `ai-bridge :8004`,
   không đổi provider của assistant. Nếu các service khác đã chạy, có thể khởi động riêng bridge bằng
   `uv run python -m ai_bridge.main` trong `services/ai-bridge` rồi khởi động lại assistant.
4. Kiểm tra trường `model` của phản hồi chat. `bridge:gpt-6.3-astra` cho biết bridge đã trả lời,
   `gateway:deepseek-v4.1-flash` cho biết assistant đã dùng dự phòng. Để quay lại Cockpit, đổi
   `LLM_PROVIDER=cockpit`, khởi động lại assistant và đóng cửa sổ bridge khi không còn dùng.

### Codex CLI trên máy dev

Chỉ bật trên máy dev đã đăng nhập bằng tài khoản ChatGPT của người chạy assistant
([ADR-0018](../04-decisions/0018-codex-cli-provider.md)). Các lượt dùng hạn mức ChatGPT và có thể hiện
trong app Codex. Không cần chép token đăng nhập hoặc OpenAI API key vào dự án.

**1. Cài và đăng nhập.** Mở PowerShell bằng tài khoản Windows sẽ chạy service. Nếu đã cài CLI, bỏ qua
lệnh `npm install`. Dự án đã đo giao thức với `codex-cli 0.179.0`.

```powershell
npm install -g @openai/codex
codex --version
codex login
codex login status
```

Hoàn tất đăng nhập ChatGPT trong trình duyệt trước khi chạy `codex login status`. Nếu PowerShell chưa nhận
lệnh `codex`, mở lại cửa sổ rồi kiểm tra `Get-Command codex`. Xem [hướng dẫn cài CLI](https://github.com/openai/codex#quickstart)
và [lệnh đăng nhập](https://learn.chatgpt.com/docs/developer-commands?surface=cli#codex-login).

**2. Chỉ khi muốn assistant gọi CLI trực tiếp**, đặt `LLM_PROVIDER=codex` trong `services/assistant/.env`.
Giữ một dòng `LLM_PROVIDER` duy nhất. Nếu dùng file cũ, bổ sung các biến còn thiếu theo cấu hình dưới đây.

```dotenv
LLM_PROVIDER=codex
CODEX_BIN=codex
CODEX_MODEL=gpt-6.3-astra
CODEX_REASONING_EFFORT=low
CODEX_TURN_TIMEOUT_S=120
LLM_FALLBACK_PROVIDER=gateway
LLM_FALLBACK_MODEL=deepseek-v4.1-flash
```

Nếu không có key hoặc URL của gateway, đặt `LLM_FALLBACK_PROVIDER=none` để chỉ dùng Codex.
Khi bật dự phòng, assistant cần cả hai biến của gateway ngay lúc tạo provider.

**3. Khởi động và kiểm tra.** Từ thư mục gốc dự án, chạy `./scripts/dev.ps1`. Nếu đã chạy, khởi động lại
assistant để nạp cấu hình mới. Khi cổng 8003 sẵn sàng, kiểm tra trong PowerShell.

```powershell
Invoke-RestMethod -Uri http://localhost:8003/health | ConvertTo-Json -Depth 3
```

Kiểm tra `provider` là `codex`, `codex.found` là `true` và `fallback.provider` là `gateway` nếu bật dự phòng.
Nếu `codex.found=false`, kiểm tra PATH của tiến trình assistant hoặc đặt `CODEX_BIN` thành đường dẫn đầy đủ
đến `codex.cmd`. `/health` không gọi model. Xem [tài liệu assistant](../03-services/assistant.md) để đọc
`configured` và xác định model đã trả lời. Để quay về cổng, đổi lại một dòng `LLM_PROVIDER=gateway` rồi
khởi động lại assistant.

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

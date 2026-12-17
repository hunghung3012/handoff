# Handoff

App cho **thợ hoàn thiện nội thất** (sàn, tường, trần) quản lý dự án với **khách hàng**:
chụp phòng → đo kích thước bằng AI → chọn vật liệu, xem trước → dự toán theo định mức →
báo giá có version → khách chấp nhận lời mời, duyệt → thi công, phát sinh → thanh toán theo đợt →
nghiệm thu, bảo hành.

Đồ án tốt nghiệp (DATN). Toàn bộ yêu cầu và quyết định nằm trong [`docs/`](docs/README.md).
AI (Claude, Copilot, Cursor…) đọc [`AGENTS.md`](AGENTS.md) trước khi sửa code.

## Kiến trúc 1 hình

```
Flutter (apps/mobile, chạy web + Android/iOS)
        │  HTTPS + Firebase ID token
        ▼
Node.js gateway (services/gateway, TypeScript, Fastify)
  auth, CRUD, luồng trạng thái, lời mời, thông báo
        │  HTTP nội bộ + X-Internal-Key
        ├──────────────► services/estimator (Python FastAPI): tính BOQ, tiền, định mức
        ├──────────────► services/vision    (Python FastAPI): đo phòng MoGe-2, retexture
        └──────────────► services/assistant (Python FastAPI): trợ lý AI gợi ý vật liệu (LLM thay được)
                 ▲
        Firebase: Auth (+ FCM); dữ liệu ở PostgreSQL, ảnh ở Cloudinary
```

Quy tắc vàng: **tiền chỉ tính ở estimator**, **trạng thái chỉ đổi ở gateway**, **app chỉ gọi gateway**.

## Cây thư mục

```
handoff/
├── AGENTS.md                 # luật cho AI đọc trước tiên
├── docs/                     # NGUỒN SỰ THẬT: yêu cầu, kiến trúc, ADR, nguồn tham khảo
├── apps/
│   └── mobile/               # Flutter (web để test nhanh, mobile để triển khai)
├── services/
│   ├── gateway/              # Node.js + TypeScript, cổng duy nhất app gọi
│   ├── estimator/            # Python: engine dự toán theo định mức
│   ├── vision/               # Python: đo phòng, retexture
│   └── assistant/            # Python: trợ lý AI gợi ý vật liệu, prompts/ có version
├── packages/
│   └── api-contracts/        # OpenAPI: hợp đồng API giữa app ↔ gateway ↔ service
├── data/
│   ├── norms/                # định mức (mã AK.xxxxx → hao phí VL/NC/máy)
│   └── prices/               # bảng giá theo khu vực/quý
├── infra/                    # docker-compose, Firebase rules
├── scripts/                  # dev.ps1 / dev.sh: chạy cả hệ thống
└── .github/workflows/        # CI: test cả 3 phần
```

## Cài đặt lần đầu

Máy dev cần thêm PostgreSQL: xem [`docs/setup/local-environment.md`](docs/setup/local-environment.md).

Cần: Node 20+ (có pnpm qua `corepack enable`), Python 3.11+ với [uv](https://docs.astral.sh/uv/), Flutter 3.41+.

```powershell
# Windows PowerShell, đứng ở thư mục handoff
./scripts/setup.ps1
```

```bash
# macOS / Linux
./scripts/setup.sh
```

## Chạy dev

```powershell
./scripts/dev.ps1        # bật Postgres + mở 4 cửa sổ: estimator :8001, vision :8002, gateway :8080, Flutter web :5173
```

Mở **http://localhost:5173** (Flutter biên dịch bản release ~1–2 phút; đăng nhập Firebase thật, vẫn có nút đăng nhập ảo).
Tuỳ chọn: `-WebPort 3000`, `-DebugBuild` (bản debug, chậm hơn nhiều), `-Chrome` (tự mở Chrome, debug, có hot reload),
`-Auth dev` (chỉ đăng nhập ảo), `-NoApp` (chỉ backend), `-Tunnel` (mở ngrok cho webhook SePay). Kiểm tra backend: http://localhost:8080/health.

Chuyển khoản VietQR (G4): trang thử `http://localhost:8080/dev/bank-transfers` (có giả lập). Chuyển tiền thật qua SePay
cần đường hầm ngrok: cài 1 lần rồi mỗi lần bật máy chạy `./scripts/dev.ps1 -Tunnel`, xem [`docs/setup/sepay-webhook.md`](docs/setup/sepay-webhook.md).

Đăng nhập dev (`AUTH_MODE=dev`, chưa dùng Firebase): chọn **Thợ** → User ID `tho1`; hoặc **Khách hàng** → `kh1`,
SĐT `0901234567` (coi như đã OTP). Khách chỉ thấy dự án sau khi chấp nhận lời mời khớp SĐT/email.

Dữ liệu mẫu (đi đúng luồng qua API: ảnh phong2 lên Cloudinary → MoGe đo → xác nhận → dự toán → báo giá đã duyệt
→ đợt thanh toán), khi dev.ps1 đang chạy:

```powershell
cd services/gateway; pnpm seed:demo D:\GraduationProject\DATN\room_measure\picture-test\phong2
oom_measure\picture-test\phong2
```

Chạy từng service riêng:

```bash
cd services/estimator && uv run uvicorn estimator.main:app --reload --port 8001
cd services/vision    && uv run uvicorn vision.main:app --reload --port 8002
cd services/assistant && uv run uvicorn assistant.main:app --reload --port 8003   # cần GEMINI_API_KEY
cd services/gateway   && pnpm dev                       # http://localhost:8080
cd apps/mobile        && flutter run -d web-server --web-port 5173
```

Lưu trữ: PostgreSQL (ADR-0006, cài theo [docs/setup/local-environment.md](docs/setup/local-environment.md)),
ảnh trên Cloudinary (ADR-0007). Máy chưa có Postgres: `STORAGE_MODE=file` trong `services/gateway/.env`.

## Test

```bash
cd services/estimator && uv run pytest
cd services/vision    && uv run pytest
cd services/assistant && uv run pytest              # -m live: gọi LLM thật
cd services/gateway   && pnpm test && pnpm test:pg   # test:pg: cùng bộ test trên Postgres
cd apps/mobile        && flutter test
```

## Thêm một chức năng mới

1. Copy [`docs/templates/feature-spec.md`](docs/templates/feature-spec.md) vào `docs/01-requirements/features/`.
2. Sửa hợp đồng API trong `packages/api-contracts/openapi.yaml`.
3. Code service (gateway hoặc Python) + test.
4. Code app trong `apps/mobile/lib/src/features/<tên>/`.
5. Cập nhật bảng nghiệp vụ và trạng thái trong `docs/01-requirements/`.
6. Quyết định lớn thì ghi ADR mới trong `docs/04-decisions/`.

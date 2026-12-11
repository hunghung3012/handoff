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
        └──────────────► services/vision    (Python FastAPI): đo phòng MoGe-2, retexture
                 ▲
        Firebase: Auth, Firestore, Storage, FCM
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
│   └── vision/               # Python: đo phòng, retexture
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

Mỗi lệnh một terminal (hoặc `./scripts/dev.ps1` mở sẵn 3 cửa sổ):

```bash
cd services/estimator && uv run uvicorn estimator.main:app --reload --port 8001
cd services/vision    && uv run uvicorn vision.main:app --reload --port 8002
cd services/gateway   && pnpm dev                       # http://localhost:8080
cd apps/mobile        && flutter run -d chrome          # test trên web
```

Kiểm tra nhanh: mở http://localhost:8080/health, gateway báo trạng thái cả 2 service Python.

Chế độ dev chạy **không cần Firebase**: gateway lưu dữ liệu trong RAM và nhận header
`X-Dev-User: <uid>:<role>` thay cho token. Xem [docs/03-services/gateway.md](docs/03-services/gateway.md).

## Test

```bash
cd services/estimator && uv run pytest
cd services/vision    && uv run pytest
cd services/gateway   && pnpm test
cd apps/mobile        && flutter test
```

## Thêm một chức năng mới

1. Copy [`docs/templates/feature-spec.md`](docs/templates/feature-spec.md) vào `docs/01-requirements/features/`.
2. Sửa hợp đồng API trong `packages/api-contracts/openapi.yaml`.
3. Code service (gateway hoặc Python) + test.
4. Code app trong `apps/mobile/lib/src/features/<tên>/`.
5. Cập nhật bảng nghiệp vụ và trạng thái trong `docs/01-requirements/`.
6. Quyết định lớn thì ghi ADR mới trong `docs/04-decisions/`.

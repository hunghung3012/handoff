# Handoff

App cho **thợ hoàn thiện nội thất** (sàn, tường, trần) quản lý dự án với **khách hàng**:
chụp phòng → đo kích thước bằng AI → chọn vật liệu, xem trước → dự toán theo định mức →
báo giá có version → khách chấp nhận lời mời, duyệt → thi công, phát sinh → thanh toán theo đợt →
nghiệm thu, bảo hành.

Đồ án tốt nghiệp (DATN). Toàn bộ yêu cầu và quyết định nằm trong [`docs/`](docs/README.md).
AI (Claude, Copilot, Cursor…) đọc [`AGENTS.md`](AGENTS.md) trước khi sửa code,
và tìm code qua biểu đồ Graphify (AGENTS.md mục 3.1) thay vì đọc cả repo.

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
│   ├── assistant/            # Python: trợ lý AI gợi ý vật liệu, prompts/ có version
│   └── ai-bridge/            # Python: API kiểu OpenAI qua Codex CLI, chỉ bật tay trên localhost
├── packages/
│   └── api-contracts/        # OpenAPI: hợp đồng API giữa app ↔ gateway ↔ service
├── data/
│   ├── norms/                # định mức (mã AK.xxxxx → hao phí VL/NC/máy)
│   └── prices/               # bảng giá theo khu vực/quý
├── infra/                    # docker-compose, Firebase rules
├── scripts/                  # dev.ps1 / dev.sh: chạy cả hệ thống
└── .github/workflows/        # CI: test cả 3 phần
```

## Quy trình làm việc với AI (hung chốt 22/12/2026)

**Luật số 1 (23/12/2026): mọi việc, kể cả việc nhỏ hay nhanh, AI phải hỏi lại hung các câu cần thiết kèm đề xuất,
chờ hung ok rồi mới làm.** Chỉ bỏ qua khi hung nói rõ "làm luôn" cho đúng việc đó. Bản giao việc của assistant trong
project không tính là hung ok. Codex được tính là đã có hung ok khi Claude trích nguyên văn lời hung duyệt đúng việc đó. Xem đầu [`AGENTS.md`](AGENTS.md).

> khung là tao giao việc , m hỏi , xong thì m ự lên kế hoạch chi tiét, giao việc, kiểm tra, nếu nó sai hoặc nó ko chịu làm thì m sẽ thực hiện, sau đó kiểm tra toàn bộ lại rồi thông báo
> nếu giữa chừng có sai sót hay cần tham khảo ý kiến của tao thì nhắn lại thôi
> và cho m toàn quyền thực hiện

Áp dụng cho mọi việc code, mục đích là đỡ tốn token Claude (bổ sung cùng ngày: Codex hết lượt thì dừng báo đổi tài khoản, xem dưới):

1. **hung giao việc.**
2. **Claude hỏi lại** những câu cần thiết, gộp một lần, kèm đề xuất.
3. **Trước khi lên kế hoạch** cho tính năng lạ hoặc phức tạp, Claude phải nghiên cứu các dự án mã nguồn mở
   trên GitHub, so sánh cách làm, kiến trúc và đánh đổi, rồi chọn phương án phù hợp với Handoff và nêu lý do.
   Claude viết kế hoạch trong `docs/ai-handoff/plans/`. Mọi kế hoạch giao AI khác phải có **thiết kế giao diện**
   gồm màn hình, thao tác và trạng thái. Nếu giao diện giữ nguyên, ghi rõ điều đó.
4. **Claude giao Codex code** theo từng bước của kế hoạch.
   Trước mỗi lần giao việc hoặc nhắn Codex, Claude báo một dòng trong thread dự án theo mẫu `🤖 Giao Codex: <việc>` để hung biết.
5. **Claude kiểm tra** từng bước và yêu cầu Codex sửa nếu sai. Nếu chưa giải quyết được thì báo hung.
6. **Claude kiểm tra lại toàn bộ** (diff, test, chạy app), gộp vào `main`, rồi báo hung.
7. Giữa chừng có sai sót hoặc cần ý kiến thì nhắn hung. Claude không cần hỏi lại từng bước.

**Khi Codex hết lượt hoặc hết credit, Claude phải DỪNG** và báo hung đổi sang tài khoản Codex khác.
Chỉ khi hung xác nhận không còn tài khoản Codex nào thì Claude mới được tự code phần đã giao.

Cách gọi Codex, thư mục cố định và quyền:
[`docs/ai-handoff/README.md`](docs/ai-handoff/README.md). Luật cho AI code: [`PROTOCOL.md`](docs/ai-handoff/PROTOCOL.md).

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
cd services/assistant && uv run uvicorn assistant.main:app --reload --port 8003   # cấu hình theo LLM_PROVIDER
cd services/ai-bridge && uv run python -m ai_bridge.main                         # tuỳ chọn, 127.0.0.1:8004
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
cd services/ai-bridge && uv run pytest && uv run ruff check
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

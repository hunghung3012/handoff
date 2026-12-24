# services/gateway (Node.js + TypeScript)

## Tài liệu API cho người test (Swagger / Postman)
`GET /v1/docs` (Swagger UI) và `GET /v1/openapi.json` (OpenAPI 3.1). Danh sách đường dẫn tự sinh qua hook `onRoute`,
thân request mẫu của luồng AI lấy từ zod (`modules/api-docs/`). Chỉ bật ở dev (`API_DOCS=auto|true|false`, auto =
khi đăng nhập ảo được phép). Collection Postman + newman: `docs/api/README.md`.

## F1 [1] Nhật ký thi công theo ngày

Thợ chủ dự án dùng `PUT /v1/projects/:id/progress`. Mỗi lần ghi cần ít nhất một dòng tiến độ,
ghi chú có nội dung, số thợ (`workers` nguyên từ 0 đến 100) hoặc ảnh. `workDate` dạng `YYYY-MM-DD`,
mặc định hôm nay theo `Asia/Ho_Chi_Minh`. Gateway từ chối ngày tương lai.

- Có dòng trong `lines` khi dự án ở `contracted` hoặc `in_progress` thì estimator tính % chung như trước.
- Bỏ `lines` hoặc gửi `[]` chỉ ghi nhật ký, kể cả ở `acceptance`. Gateway giữ nguyên % chung,
  thời điểm cập nhật tiến độ, trạng thái dự án và đợt thanh toán.
- Tải ảnh `kind=progress` của dự án trước, gửi tối đa 10 `photoIds`. Mỗi ảnh có thể có một mục trong
  `photoTags` với `photoId`, `stage` (`before`, `during`, `after`) và `lineIndex` tính từ 0 trong báo giá
  đã duyệt hoặc `taskId` của việc tự thêm hay phát sinh trong lịch cùng dự án. Không gửi cả hai.
  Bỏ cả hai cho ảnh chung. Sau khi xoá việc tự thêm, ảnh vẫn còn, đọc ra `taskId: null`.

Thợ và khách đã liên kết xem `GET /v1/projects/:id/progress`. Mỗi mục `history` có `workDate`,
`workers` và `photos[]` kèm `lineIndex`, `taskId`, `stage`. Trường số thợ và thông tin gắn ảnh
chưa ghi có giá trị `null`. Migration `0034_progress_day` thêm `work_date`, `workers`, `photo_tags`
vào `progress_updates`. Khi đọc bản cũ thiếu ngày hoặc `work_date IS NULL`, gateway lấy ngày
của `created_at` theo giờ Việt Nam.

## F1 [6] Lịch thi công

Thợ chủ dự án xem thử bằng `POST /v1/quotes/:id/schedule-preview` cho báo giá `draft` hoặc
`approved`. Gửi `startDate`, `workers` (1–100), `workSunday`. Có thể thêm `order`, `days`,
`workersByRef`, `freeTasks`. Các tuỳ chọn này trừ `startDate` cũng nằm trong `terms.schedule`
nếu thợ muốn lưu vào báo giá. PATCH điều khoản không gửi `schedule` giữ cấu hình hiện có.
Riêng PATCH nháp nhận `terms.schedule: null` để xoá hẳn trường này khỏi điều khoản.
Báo giá cũ không tự thêm trường khi đọc hoặc kiểm tra mã khoá.

- `ref` có dạng `line:<index>` từ 0 hoặc `free:<id>`. `days` và `workersByRef` là bảng theo ref.
  Mỗi việc trong `freeTasks` có `id`, `name`, `days` và `kind` là `work` hoặc `wait`.
- Khi đổi dự toán, preview bỏ ref thừa khỏi thứ tự và các bảng, nối ref thiếu vào cuối thứ tự
  thợ đã chọn. Kết quả có `removedRefs`, `addedRefs`, `tasks` theo thứ tự thực và `endDate`.
  Không có `order` thì [estimator](estimator.md) chọn trình tự. Gateway chuyển nguyên tài nguyên
  nhân công theo chỉ số dòng dự toán, kể cả đơn vị cũ `cong`. Preview không ghi dữ liệu.

Thợ và khách đã liên kết đọc `GET /v1/projects/:id/schedule`. Chưa tạo trả `{schedule: null}`.
Đã tạo trả `schedule` có `tasks`, kèm `unscheduledChangeOrders` gồm phát sinh tăng đã duyệt
chưa gắn thanh. Tình trạng lấy theo [máy trạng thái](../01-requirements/state-machines.md).
Các lệnh ghi dưới đây trả cả lịch, chỉ thợ chủ dùng khi `contracted`, `in_progress` hoặc `acceptance`.

| Lệnh | Dữ liệu |
|---|---|
| `POST /v1/projects/:id/schedule` | `workers`, `workSunday`, `quoteId?` của hợp đồng và `tasks` theo thứ tự lưu. Mỗi thanh có `ref, start, end, workers`, việc tự thêm cần `name, kind` (work/wait). Đúng một thanh mỗi dòng. Server tính lại `laborCong` và `basis`. |
| `POST /v1/projects/:id/schedule/tasks` | `start, end, workers` và `kind: free` kèm `name, dayKind?` hoặc `kind: change_order` kèm `changeOrderId`. |
| `PATCH /v1/schedule-tasks/:id` | `start?, end?, workers?, name?, done?, shiftFollowing?`. Dòng báo giá giữ tên và lấy % từ tiến độ. Đổi số thợ mà bỏ end thì estimator tính lại từ công đã lưu nếu có công. |
| `DELETE /v1/schedule-tasks/:id` | Chỉ xoá việc tự thêm. |

Mỗi lịch có tối đa 200 thanh, trong đó tối đa 50 việc tự thêm. Migration `0036_schedules`
khóa duy nhất theo dự án, dòng và phát sinh. Khi dời trễ kèm `shiftFollowing`, gateway gửi các thanh
trước thay đổi cho `/schedule/shift`. Bao gồm cả việc nối tiếp bắt đầu đúng ngày kết thúc cũ và
còn kéo dài sau đó. PostgreSQL khóa dòng lịch trước khi đọc thanh, ghi cùng giao dịch.
RAM/file so phiên bản và ghi một lần. Tạo trùng hoặc gặp thay đổi đồng thời trả 409, cần tải lại.

## F1 [3] Thợ xác nhận thay khách và sửa báo giá đã gửi

Theo [ADR-0026](../04-decisions/0026-on-behalf.md), các route POST dưới đây nhận cả khách
đã liên kết và thợ chủ dự án. Thợ gửi `onBehalf: { confirmedOn, note?, photoIds? }`. Khách bỏ
`onBehalf`. Sai quy tắc này hoặc ngày đồng ý sau hôm nay theo giờ Việt Nam trả 400.
Người không thuộc dự án hoặc ảnh ngoài dự án trả 404.

| Route | Điều kiện | Loại ảnh | Kết quả khi thợ xác nhận |
|---|---|---|---|
| `/v1/quotes/:id/approve` | `sent` | `handover` | Khóa báo giá, ký hợp đồng, sinh đợt |
| `/v1/change-orders/:id/approve` | `sent` | `handover` | Duyệt phát sinh theo hạng mục |
| `/v1/milestones/:id/pay` | `due` hoặc `overdue`, thợ không xác nhận thay cho phát sinh đã có `transferRequestId` | `payment` | Ghi `client_paid` rồi `confirmed` trong một giao dịch |
| `/v1/projects/:id/handover` | `acceptance`, mọi mục lỗi đã đóng | `handover` | Bắt đầu bảo hành |

Gateway ghi thêm `confirmedBy` (uid thợ) và `confirmedAt` (giờ hệ thống) trong `onBehalf`.
Riêng dự án trả trường `handoverOnBehalf`. Không đưa dữ liệu này vào `snapshotOf`.
F1 [4] Khi đọc danh sách, chi tiết và khi xác nhận thay, gateway thêm `photos` gồm
`id`, `thumbUrl`, `url`, `expiresAt` trong bằng chứng. URL ký 1 giờ, không lưu vào DB.
Đợt gắn phát sinh đã có yêu cầu G4 trả thêm `hasTransferRequest: true` để thợ ghi tiền ở thẻ phát sinh.
Thợ dùng `POST /v1/quotes/:id/revise` để sửa bản đã gửi, không cần xác nhận thay.
Hai adapter kiểm tra trạng thái ngay lúc ghi. Trên PostgreSQL, thay đổi bản cũ và tạo bản nháp
nằm trong cùng transaction. Tranh chấp với duyệt trả 409 cho thao tác đến sau.

## Vùng giá và dự toán TT38

### B1 [2.1], [2.2]

Khi tạo dự án, `region` tường minh phải có bảng giá và đặt `regionSource=manual`. Nếu bỏ trống,
gateway nhận diện Hà Nội, Đà Nẵng, TP.HCM ở cuối địa chỉ sau khi bỏ dấu, tên nước và mã bưu chính.
Khi không nhận ra, dùng `priceRegion` của thợ, cuối cùng là `da-nang`.
PATCH `region` giữ lựa chọn khi sửa địa chỉ. PATCH `regionSource: "address"` tính lại ngay và theo
địa chỉ từ lần sau. Không gửi cả hai trường cùng lúc.

Migration 0031 đặt mọi dự án cũ thành thủ công và chuyển mọi vùng `ha-noi` cũ sang `da-nang`,
kể cả địa chỉ tại Hà Nội. File cũ được nhận biết qua việc chưa có `regionSource`.
Dự toán, báo giá, hợp đồng và phát sinh đã lưu giữ nguyên.

### C2, D2 [2.3]

Chỉ chủ dự án gọi được `GET /v1/projects/:id/catalog/work-items` và `/work-items/:code` cùng tiền tố.
Gateway lấy vùng từ dự án, chuyển `q, group, kind, common, offset, limit` sang estimator và trả camelCase.
`/catalog/works` tiếp tục phục vụ tám khóa cũ.

Tạo và xem thử dự toán dùng cùng quy tắc. Không có `roomId` thì tên dòng là “Việc chung”.
Trường hợp này và `surface=other` bắt buộc có `quantity` dương, tối đa 1.000.000 với ba chữ số lẻ.
Nhập tay chỉ cần phòng tồn tại nếu có ID. Gateway chuyển chuỗi thập phân, không gửi kích thước cả phòng
và lưu `quantitySource=manual`. Nếu bỏ trống, lấy diện tích đã xác nhận và lưu `measured`.
Kiểm trùng theo phòng, bề mặt và `normCode` do estimator trả về trước khi lưu.
Phát sinh theo hạng mục nhận thêm `other` và mã định mức, giữ quy tắc khối lượng cũ.

Khi gửi báo giá còn giá ước tính, gateway trả 409 `CONFLICT` kèm `error.details.estimatedResources`
và giữ bản nháp. Sau khi thợ xác nhận, gửi lại với `acknowledgeEstimated: true`. Dự toán cũ thiếu trường
này vẫn gửi như trước. Các dòng báo giá chỉ sao chép thông tin công việc và sản phẩm được chọn.
API khách, PDF báo giá và hợp đồng không kèm cảnh báo giá nội bộ.

## Chat E7a

Module `chats` lưu cuộc chat, tin và ảnh qua Store. `ChatHub` chuyển sự kiện
`message.new`, `conversation.read`, `typing` qua WebSocket. App gửi tin và cập nhật mốc đã đọc
qua HTTP. Ảnh được tải lên trước, sau đó gửi cùng danh sách ID trong tin.

## Trợ lý AI trả lời dần (C5, ADR-0017)

**C2 [2.4]** `work-adapter.ts` giữ tám khóa cũ trước, sau đó thêm việc hay làm có nhóm vật liệu
theo `commonRank`. Tối đa 60 cặp bề mặt và công việc, chỉ gồm sàn, tường, trần. Gateway nhớ ánh xạ
theo vùng trong vòng đời service. Giá sản phẩm vẫn được tra khi đọc hội thoại.

Khi gửi sang assistant, mỗi nhóm dùng một mã đại diện. Khi nhận về, gateway chọn hao phí đầu tiên
cùng nhóm trong đúng định mức của bề mặt và công việc đó. Các dòng phụ thợ đã chọn vẫn được giữ.
Đề xuất mới lưu `resourceId` thật và `categoryId`. Đề xuất dùng mã đại diện được chuyển khi đọc,
kể cả trong lịch sử tin nhắn.

`assistant.service.ts` `send()` gọi `python.assistantChatStream` (NDJSON `/chat/stream`), mỗi sự kiện đẩy xuống socket
của **thợ** qua cùng `ChatHub`: `{type:"assistant.progress", scope:"chat", conversationId, turnId, seq, event}`
(`event` = `status` / `thinking` / `text` / `pending` / `blocked` của assistant, `text` và `thinking` gom 100 ms), hết lượt (xong
hoặc lỗi) `{type:"assistant.done", scope, conversationId, turnId}`. POST `/v1/assistant/conversations/:id/messages` trả
và lưu y như trước (WS chỉ để xem trước). Khách không nhận sự kiện trợ lý.
Nhập vật liệu qua AI (C6) dùng y như vậy với `scope:"import"`, `importId` (NDJSON `/material-import/chat/stream`).
Chỉ gửi trạng thái "Đang kiểm giá" khi gọi estimator dựng bảng.

Khi assistant chặn một lượt đã phát tiến trình, gateway đẩy hết phần đang gom rồi chuyển nguyên
`event: {"type":"blocked","message":"<câu từ chối>"}` qua WebSocket. App cần bỏ chữ tạm và khung suy nghĩ
của đúng `turnId` và chỉ hiện câu từ chối.
`blocked` không kết thúc luồng. Gateway vẫn đọc `final` để lưu tin trợ lý và gửi `assistant.done` khi xong.
Các sự kiện tiến trình, kể cả `thinking`, chỉ đi qua bộ nhớ tạm và WebSocket, không ghi vào lịch sử.

### Lượt nhập vật liệu (C6 [3])

- `POST /v1/me/materials/imports/:id/messages` nhận `{"text":"Sơn dùng đơn vị nào?"}` và trả phiên đã cập nhật.
  Khi chưa có dữ liệu, assistant trả lời về vật liệu kèm gợi ý tải file. Gateway lưu tin người dùng và lời cuối,
  bỏ qua `materialImportApply`, giữ `rows: []` và `ready: false`.
- Sau khi mọi file đã đọc xong, nếu có tài liệu, lượt nền gửi `event: "start"`, lịch sử, toàn bộ bảng hiện tại
  và `new_files: [{file_id, file_name}]`. Danh sách này chỉ gồm file mới đọc thành công, theo thứ tự tải,
  không lặp theo số bảng. Gateway giữ danh sách trong `aiState` đến khi lưu kết quả hợp lệ, loại file đã xoá.
  Các sự kiện `import.file` đi trước `assistant.progress`. Sau khi lưu kết quả hoặc lỗi, gateway phát `assistant.done`.
- Nếu nhận `blocked` hoặc `final.response.scope="out"`, gateway lưu câu từ chối như tin AI, giữ bảng và
  trạng thái ghép cột, sửa ô, bỏ dòng trước đó. Lượt này không gọi estimator và trả `ready: false`.

Chạy: `pnpm dev` (port 8080). Test: `pnpm test`. Kiểu: `pnpm typecheck`.

## Nhập vật liệu qua AI: phiên nhiều file (C6, ADR-0020)

`material-imports/` + `import-files.ts`: `POST /v1/me/materials/imports` không file → phiên rỗng (dùng lại phiên rỗng
cũ), trả `{id}` ngay. `POST …/:id/files` (multipart nhiều file xlsx/csv/pdf/png/jpg/heic, ≤ `MATERIAL_IMPORT_MAX_BYTES`)
lưu bản gốc lên Cloudinary rồi trả danh sách ngay (`storage_url` ký, `thumbnail_url` cho pdf/ảnh); chạy nền: đọc
từng file (Excel/CSV/PDF qua estimator `/materials/import/extract`, ảnh qua assistant `/material-import/read-image`)
→ `status` `uploaded → extracting → ready | failed`, WS `import.file` → đọc xong cả đợt thì lượt AI nền.
`GET …/:id/files`, `GET …/files/:fileId` (kèm `document`), `DELETE …/files/:fileId`, `GET …/:id/source` (bảng gộp).
Phiên dở (C6 [7]): `GET /v1/me/materials/imports?status=open|done`, `DELETE …/:id` (chỉ phiên chưa nhập, xoá bản gốc).
`POST …/:id/messages` chạy được cả khi chưa có file; tin từ chối (ngoài phạm vi) lưu như tin AI thường.

## Cấu trúc
```
src/
  main.ts                 # khởi động server
  app.ts                  # buildApp(): đăng ký plugin + module (dùng cho test)
  config.ts               # đọc env bằng Zod
  shared/
    access.ts             # projectForUser / ownedProject / clientProject
    auth.ts               # dev auth + Firebase auth, requireRole()
    errors.ts             # AppError + error handler chuẩn
    rate-limit.ts         # giới hạn tần suất theo khoá (uid), cửa sổ trượt, RAM
    text.ts               # fold(): bỏ dấu tiếng Việt để tìm không dấu
    phone.ts              # chuẩn hoá SĐT VN về E.164
    state-machine.ts      # assertTransition()
  geo/                    # bản đồ dùng chung (ADR-0008): place.ts (kiểu Place + PlaceInput Zod), provider.ts (GeoProvider),
                          # mapbox.ts, nominatim.ts, cached.ts (cache TTL), index.ts (createGeoProvider theo config)
  storage/
    file-storage.ts       # FileStorage: CloudinaryStorage | FakeStorage (ADR-0007)
  store/
    store.ts              # interface Store (repository)
    memory-store.ts       # STORAGE_MODE=memory (RAM) | file (RAM + ghi .data/db.json)
    pg/                   # STORAGE_MODE=postgres: pg-store.ts, migrations.ts, migrate-cli, import-json-cli
  clients/                # HTTP client gọi estimator, vision
  modules/
    geo/                  # /v1/geo/reverse, /v1/geo/search qua GeoProvider, giới hạn tần suất / người dùng
    auth/                 # /v1/auth/config, /v1/me, /v1/auth/register (chọn vai trò lần đầu, Firebase)
    health/               # GET /health
    catalog/              # C1, C6: catalog, vật liệu của thợ, chi tiết và lịch sử giá
    material-imports/     # C6: nhập vật liệu từ file theo mẫu / qua AI (phiên, bảng đã kiểm, nhập)
    clients/              # A3: khách hàng của thợ
    profiles/             # A2: hồ sơ thợ (/v1/me/profile, logo), thẻ thợ cho khách của dự án
    projects/             # B1: dự án (tạo kèm lời mời)
    invites/              # A5–A7: lời mời
    documents/            # E6, H2: tải PDF báo giá / hợp đồng / biên bản (estimator dựng)
    estimates/            # C2 + D2: chọn công việc theo bề mặt → estimator → lưu dự toán (nội bộ thợ)
    acceptance/           # H1: punch list, nhận bàn giao → bảo hành, đóng / huỷ dự án
    change-orders/        # F3: phát sinh thêm/bớt, estimator tính chênh, khách duyệt → giá trị HĐ
    payments/             # G1–G3 + F1: đợt thanh toán (sinh khi duyệt báo giá), tiến độ, mở đợt theo mốc
    schedule/             # F1: xem thử, lưu và dời lịch thi công
    bank-transfers/       # G4: yêu cầu chuyển khoản VietQR, webhook SePay, đối soát, giả lập + trang test /dev/bank-transfers
    wall-condition/       # B6 (thử nghiệm): ảnh tường → vision /wall-condition, trang test /dev/wall-condition
    room-conditions/      # B6: tình trạng khu vực (ảnh khảo sát → hàng đợi vision, % tiến độ, tick lỗi, xác nhận → AI dự toán)
    photos/               # ảnh dự án: multipart → FileStorage (Cloudinary), URL ký, thu nhỏ
    previews/             # C3: mẫu bề mặt (vision), xem trước vật liệu = job nền → ảnh trước/sau lên Cloudinary
    quotes/               # E1, E3, E5: báo giá từ dự toán, gửi, version, khách duyệt, khoá snapshot
    rooms/                # B1–B5: phòng, số đo (nhập tay / ảnh → vision job nền), xác nhận
test/                     # vitest, gọi app.inject()
```

## Lưu dữ liệu

### Vật liệu của thợ (C6)

`GET /v1/me/materials/:id` trả vật liệu, lịch sử giá mới trước và danh sách dự toán đang dùng.
`POST /v1/me/materials` nhận `fromCatalogId` để thêm từ Sở XD. Gateway lấy giá công bố theo khu vực
mặc định của thợ và ghi nguồn `catalog`. Tạo mới hoặc đổi giá ghi một mốc vào `material_price_history`.
Nhập file ghi lịch sử trong cùng giao dịch. Xoá vật liệu sẽ xoá các mốc giá liên quan.
`STORAGE_MODE=file` (mặc định trong `.env.example`): dữ liệu ghi ra `services/gateway/.data/db.json` (đã gitignore) sau mỗi lần sửa, tắt server không mất. Xoá file để làm lại từ đầu. Test dùng `memory`.

## Đăng nhập
Xem [docs/setup/firebase.md](../setup/firebase.md): `AUTH_MODE=dev|firebase`, `ALLOW_DEV_LOGIN`, bảng `users`.

### Xác thực
`shared/token-verifier.ts` kiểm ID token Firebase ở mọi request:
- Chữ ký + hạn token: tại chỗ (`verifyIdToken` không `checkRevoked`, chứng chỉ Google đã cache), không gọi mạng.
- Phiên tối đa `SESSION_MAX_HOURS` (mặc định 10) tính từ `auth_time` (lúc đăng nhập, giữ nguyên khi token tự làm mới):
  quá thì 401, app cũng tự đăng xuất cùng mốc (`SESSION_HOURS`).
- Token bị thu hồi / tài khoản bị khoá: hỏi Firebase (`getUser`) **tối đa 1 lần mỗi uid trong `AUTH_REVOCATION_CHECK_S`**
  (mặc định 300 s). Trước đây `verifyIdToken(token, true)` hỏi ở mọi request: đo 16/12/2026 mất ~300 ms/lần (lần đầu
  ~800 ms) trong khi API chỉ 10–50 ms. Đổi lại: token bị thu hồi còn dùng được tối đa 5 phút.

## Dev auth
Header `X-Dev-User: <uid>:<role>[:<phone>][:<email>]`, role = `contractor` | `client`.
Ví dụ khách: `X-Dev-User: kh1:client:+84901234567:an@example.com`.
Ở dev, SĐT/email trong header coi như đã xác thực.

## Bản đồ
Mọi thứ liên quan vị trí đi qua `src/geo` (ADR-0008):
- **Lưu vị trí ở bảng mới**: migration thêm cột kiểu `${schema}.place` (vd. `ALTER TABLE x ADD COLUMN location app.place`),
  khai báo cột trong `json` của bảng ở `pg-store.ts`, type `location?: Place`, body Zod `location: PlaceInput.optional()`,
  lưu bằng `toPlace(body.location)`. CHECK của DOMAIN chặn toạ độ / source sai ngay ở DB.
- **Dò địa chỉ trong code server**: nhận `geo: GeoProvider` từ `Deps` (test truyền `fakeGeo` trong `test/helpers.ts`).
- **Khả năng mới** (vd. tuyến đường / khoảng cách): thêm phương thức vào `GeoProvider`, cài ở `mapbox.ts` / `nominatim.ts`
  (+ cache ở `cached.ts` nếu cần), thêm route `/v1/geo/<tên>` trong `modules/geo` có `limiter.hit(uid)`.
- Env: `MAPBOX_TOKEN` (không có → Nominatim, chỉ dev), `GEO_COUNTRY` (vn), `GEO_LANGUAGE` (vi), `GEO_CACHE_TTL_S` (600),
  `GEO_CACHE_MAX` (1000), `GEO_RATE_PER_MIN` (60 lần/phút/người dùng → 429 `RATE_LIMITED`).

## Giá thị trường (C8)

| API | Việc |
|---|---|
| `GET /v1/market/config` | Nhóm phổ biến + sàn hiện trong nút Sàn, đọc từ `data/market-search/config.json` |
| `GET /v1/market/recent` | Tối đa 10 từ khoá gần nhất của thợ, không có giá |
| `POST /v1/market/search` `{ q }` | Tra Serper Shopping đúng 1 lần (2 lượt), không cache. Trả `items[]` + `referenceRange` |

Chỉ thợ. Biến môi trường: `SERPER_API_KEY` (chung với Cửa hàng), `MARKET_SEARCH_RATE_PER_MIN` (10), `MARKET_CONFIG_FILE`. Migration 0032.
Lưu món: `POST /v1/me/materials` với `via: "market"`. Quyết định: ADR-0022.

## Tìm cửa hàng (C7)
`src/shops` (ADR-0014): `ShopSearchProvider` (`serper.ts` gọi Serper `/maps` với `ll=@lat,lng,<zoom>z`), bọc
`createCachedShopSearch` (khoá = câu tìm chuẩn hoá + tâm làm tròn 0,01°). `modules/shops`: `GET /v1/shops/keywords`,
`GET /v1/shops/search` (chỉ thợ): đọc `SHOP_KEYWORDS_FILE` mỗi lần, gọi song song mỗi câu, gộp trùng, `distanceKm`
haversine từ đúng tâm, sắp gần → xa, từ khoá lỗi vào `failed[]`. Test truyền `shops` giả qua `testApp({ shops })`
(mặc định `null` = chưa cấu hình, không gọi Serper thật). Đại lý đã lưu: `/v1/me/saved-shops` (GET / POST upsert theo
`placeKey` / PATCH ghi chú / DELETE), `store.savedShops`, bảng `saved_shops` (migration 0023, giờ mở cửa 0024).
Giờ mở cửa: `normalizeHours` (`src/shops/hours.ts`) thêm `openNow` / `todayHours` / `weeklyHours` theo giờ VN cho cả 2 API.
- Env: `SERPER_API_KEY` (không có → 502 báo thiếu key), `SHOP_KEYWORDS_FILE` (`../../data/shop-search/keywords.json`),
  `SHOP_SEARCH_CACHE_TTL_S` (86400), `SHOP_SEARCH_CACHE_MAX` (2000), `SHOP_SEARCH_ZOOM` (14),
  `SHOP_SEARCH_RATE_PER_MIN` (10), `SHOP_SEARCH_RADIUS_KM` (15, tiệm xa hơn bị bỏ), `SHOP_SEARCH_MAX_RESULTS` (100).

## Thêm module
1. Copy `src/modules/clients` → đổi tên.
2. Khai báo schema Zod, service (logic + quyền), routes.
3. Đăng ký trong `src/app.ts`.
4. Thêm test trong `test/`.

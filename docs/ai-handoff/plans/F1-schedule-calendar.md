# Kế hoạch: lịch thi công thanh màu, chụp ảnh theo việc, thợ xác nhận thay khách

- Mã nghiệp vụ: F1 (kèm E1, E5, F3, G2, H1) · Nhánh: `feature/F1-schedule-calendar` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md). Viết trên `main` tại `c39a428`, nhánh tách từ `e086611` (24/12/2026).
- **Trạng thái: hung đã duyệt (24/12/2026).** Chỗ ghi ❓ ở mục 9 còn chờ người biết nghề xem.

## 1. Mục tiêu (người dùng thấy gì)

1. **Báo giá (nháp):** thợ nhập ngày bắt đầu và số thợ. App hiện danh sách việc kèm số ngày gợi ý và ngày xong.
   Thợ sửa số ngày, đổi thứ tự, bấm "Thêm việc" cho việc không tính tiền (vd. "Chờ chống thấm khô, 2 ngày"), hoặc bỏ trống hết.
2. **Khách duyệt** trong app, hoặc thợ bấm **"Khách đã duyệt"**.
3. **Tab Tiến độ, "Tạo lịch":** biểu đồ thanh màu hiện ngay ở dạng nháp. Thợ kéo sửa rồi bấm "Dùng lịch này", lúc đó mới lưu và khách mới thấy.
4. **Lúc làm:** kéo thanh để dời, kéo mép để đổi số ngày, bấm một ngày để xem việc, số thợ, ghi chú và ảnh của ngày đó.
5. **Chụp ảnh** trong app, gắn vào việc, nhãn Trước / Đang làm / Xong. Lưu được khi % không đổi. Khách thấy hết ảnh.
6. **Thợ xác nhận thay khách** ở 4 chỗ: duyệt báo giá, duyệt phát sinh, trả tiền từng đợt, nhận bàn giao. Luôn ghi rõ là thợ xác nhận.

### Tham khảo GitHub
OpenConstructionERP (`tham_khao/OpenConstructionERP`, commit `b3cb6a9f`). Chỉ học cách làm, viết mới bằng Dart / Python, **không chép code**.
| Lấy | Ở đâu |
|---|---|
| Thanh có ngày bắt đầu, ngày kết thúc (tính cả ngày cuối), %; kéo thân để dời, kéo mép để đổi độ dài, làm tròn theo ngày | `frontend/src/shared/ui/Gantt/GanttChart.tsx` |
| Số ngày = giờ công ÷ (số thợ × giờ mỗi ngày), bỏ qua ngày nghỉ, xem trước rồi mới tạo | `backend/app/modules/schedule/service.py` (`_position_effort`, `_plan_from_boq`) |
| Mỗi ngày một trang: việc, số thợ, ghi chú, ảnh | `frontend/src/features/daily-diary/` |

**Làm khác họ:** thứ tự theo trình tự sửa nhà, không theo thứ tự dòng dự toán; không cộng thêm 10 % vì đã làm tròn lên từng nhóm việc;
kéo trễ thì hỏi "Dời luôn các việc sau?" (họ chỉ đổi việc đang kéo).

### Thiết kế giao diện
Dùng `ColorName`, `AppText`, `AppButton`, `AppCupertinoAlertDialog`, `app_bottom_sheet` sẵn có. Font Roboto, bo góc 12.

**Biểu đồ (tab Tiến độ, đầu trang, trên phần "Hoàn thành chung")**
- Cột tên việc cố định bên trái (112 dp, tối đa 2 dòng), phần ngày cuộn ngang. Mở ra tự cuộn tới hôm nay.
- 2 mức xem: **Ngày** (36 dp / ngày) và **Tuần** (12 dp / ngày). Hàng cao 44 dp. Chủ nhật nền xám nhạt, hôm nay có vạch dọc màu chính.
- Màu thanh, luôn kèm chữ (không chỉ dựa vào màu): Xong xanh lá · Đang làm xanh dương (phần đã làm tô đậm theo %) · Chậm cam · Chưa làm xám.
- Việc không tính tiền: nền trắng viền xám. Phát sinh: chữ nhỏ "PS #n".
- **Kéo:** bấm thanh để chọn, hiện 2 tay nắm ở mép (vùng chạm ≥ 44 dp). Nhấn giữ thân thanh rồi kéo để dời, kéo tay nắm để đổi độ dài.
  Vuốt bình thường vẫn là cuộn. Lúc kéo hiện nhãn "9/1 đến 13/1 · 4 ngày làm".
- Thả tay → nếu việc trễ đi và có việc sau: hộp "Dời luôn N việc sau?" [Dời cả] [Chỉ việc này] [Huỷ]. Lỗi mạng → thanh về chỗ cũ + toast.
- Không kéo được thì vẫn làm được: chạm 2 lần vào thanh (hoặc nút ⋮ ở cột tên) mở trang dưới có ô ngày bắt đầu, số ngày, số thợ.
- Khách: cùng biểu đồ, không có tay nắm, không có nút sửa.

**Trang một ngày** (bottom sheet, mở khi bấm vào đầu cột ngày; mặc định hôm nay): việc trong ngày kèm thanh trượt % · Số thợ có mặt (− 3 +) ·
Ghi chú · nút **Chụp ảnh** và **Chọn ảnh** · ảnh đã lưu của ngày đó · nút Lưu. Ngày tương lai: chỉ xem việc.

**Ảnh:** mỗi tấm vừa chụp có 2 dòng chọn dưới lưới ảnh, áp cho cả lượt: Việc (gợi ý việc đang làm hôm đó, hoặc "Ảnh chung") và
nhãn Trước / **Đang làm** / Xong. Chạm một tấm để sửa riêng tấm đó.

**Trang một việc:** ngày, số thợ, %, ảnh xếp theo thời gian; có ảnh Trước và Xong thì hiện `BeforeAfterSlider`.
Kéo % lên 100 mà chưa có ảnh Xong → hỏi "Chụp ảnh hoàn thành?" [Chụp] [Để sau].

**Trạng thái:** đang tải dùng `SkeletonList`; chưa ký giữ câu hiện tại; đã ký chưa có lịch → thẻ "Chưa có lịch thi công" + nút "Tạo lịch"
(khách thấy "Thợ chưa tạo lịch"). **Dự án không tạo lịch vẫn dùng tab Tiến độ như cũ.**

## 2. Phạm vi
- **Được sửa:** `services/estimator` (`schedule.py` mới, `main.py`, `documents.py`, test) · `data/schedule/` mới · gateway `modules/{schedule (mới),quotes,change-orders,payments,acceptance,documents,projects}`,
  `shared/on-behalf.ts` mới, `store/`, `clients/python.ts`, test · Flutter `features/schedule/` mới, `features/{payments,quotes,change_orders,acceptance}`, `common/upload/`, `common/widgets/on_behalf_dialog.dart`, `ios/Runner/Info.plist`, test · `packages/api-contracts/openapi.yaml` · docs.
- **Không sửa:** cách tính tiền, `/progress/overall`, điều kiện mở đợt thanh toán, `bank-transfers`, chat, vision, assistant. **Không thêm thư viện.**

## 3. Hiện trạng code
| File | Đang làm gì |
|---|---|
| `gateway/src/modules/quotes/quotes.schema.ts` | `Terms` có `startDate`, `endDate` (chuỗi, có thể rỗng). Không có số thợ. |
| `gateway/src/modules/quotes/quotes.service.ts` | `respond()` chỉ nhận khách (`clientProject`). `fromEstimate` giữ đúng thứ tự dòng dự toán nên `quote.lines[i]` ứng với `estimate.result.lines[i]`. `snapshotOf` có `terms`. |
| `gateway/src/modules/payments/payments.service.ts` | `getProgress` / `updateProgress`; `pay` chỉ khách; `confirm` cần `client_paid`. |
| `gateway/src/modules/payments/payments.routes.ts` | `ProgressBody.lines` bắt buộc ≥ 1 dòng, nên không lưu được ảnh khi % không đổi. |
| `gateway/src/modules/change-orders/change-orders.service.ts` | `respond()` chỉ khách. Loại `manual` tự duyệt khi Xuất. |
| `gateway/src/modules/acceptance/acceptance.service.ts` | `handover()` chỉ khách; còn mục lỗi chưa đóng thì 409. |
| `gateway/src/store/types.ts` | `ProgressUpdate { changes, note, photoIds, createdAt }`, không có ngày làm, số thợ, ảnh thuộc việc nào. |
| `estimator/src/estimator/models.py` | `CalcLine.resources[]` có `kind="labor"`, `quantity`, `unit` ("công" hoặc "cong"). Dòng nhân công của việc đã nhân khối lượng. |
| `data/catalog/tt38/works.json` | 12 nhóm việc (`pha-do`, `xay`, …) theo mã; `sort` là thứ tự hiển thị, **không** phải trình tự thi công. |
| `mobile/.../payments/presentation/payments_tab.dart` | `ProgressTab`: thanh trượt %, ghi chú, `PhotoAttachField`; nút Lưu tắt khi `_edit` rỗng. |
| `mobile/.../common/upload/photo_attach.dart` | `pickWithImagePicker` chỉ `pickMultiImage`. `PickPhotos` truyền vào được. |
| `mobile/.../common/widgets/before_after_slider.dart` | So 2 ảnh, dùng lại. |

## 4. Quy tắc nghiệp vụ

**Tính lịch (estimator, `Decimal`)**
- Công của dòng = Σ `quantity` của tài nguyên `kind = labor` có đơn vị công. Số ngày thô = công ÷ số thợ.
- Trình tự: `data/schedule/trade-order.json`, khớp **tiền tố mã định mức dài nhất** trước, rồi tới nhóm việc, không khớp thì xếp cuối phần thô.
  Thứ tự đầu: phá dỡ → mái → xây → điện nước đi ngầm (`BA.14`, `BA.16`, `BB.4`) → trát → láng, chống thấm → trần, vách → ốp → lát → bả (`AK.82`) → sơn (`AK.84`) → cửa → thiết bị điện nước.
  Cùng bước thì theo thứ tự phòng trong dự toán.
- Các dòng **cùng bước** nối nhau bằng phần lẻ của ngày rồi mới làm tròn, để 10 dòng nhỏ 0,2 công không thành 10 ngày. Bước mới bắt đầu ở ngày làm việc kế tiếp. Mỗi thanh dài ít nhất 1 ngày, hai thanh được trùng ngày.
- Một đội làm lần lượt. Song song do thợ tự kéo.
- Ngày làm: thứ Hai tới thứ Bảy. Có công tắc "Làm cả Chủ nhật". Ngày bắt đầu rơi vào ngày nghỉ thì lùi tới ngày làm kế tiếp.
- Việc tự thêm có 2 kiểu: **Việc làm** (tính ngày làm) và **Chờ** (khô, giao hàng; tính cả ngày nghỉ).
- **Trình tự chỉ để xếp thứ tự các việc có trong báo giá.** Không tự thêm việc: báo giá chỉ có ốp tường thì lịch có đúng 1 thanh ốp tường.
- Dòng không có công: 1 ngày, `basis = "default"`, app ghi "ước lượng". Có công: `basis = "norm"`.
- Dời các việc sau: chỉ các việc **bắt đầu từ ngày kết thúc cũ trở đi**, chưa 100 %, dời cùng số ngày làm. Việc đang chạy song song đứng yên.

**Tình trạng (gateway tính khi đọc, ngày theo `Asia/Ho_Chi_Minh`):** `done` (100 % hoặc đánh dấu xong) → `late` (ngày kết thúc < hôm nay) → `doing` (% > 0 hoặc đã tới ngày bắt đầu) → `todo`.
% lấy từ `project.progress` theo `lineIndex`, **không lưu bản thứ hai** trong lịch.

**Tiền:** lịch không đụng tới % chung hay đợt thanh toán. Việc tự thêm và phát sinh chỉ có nút Xong, không vào % chung.

**Thợ xác nhận thay**
- Cùng route khách đang dùng. Người gọi là thợ chủ dự án thì body **bắt buộc** có `onBehalf: { confirmedOn: YYYY-MM-DD, note?, photoIds? }`; thiếu → 400. Khách gửi `onBehalf` → 400.
- Trạng thái xuất phát không đổi: báo giá, phát sinh phải `sent`; đợt phải `due | overdue`; bàn giao cần `acceptance` và mọi mục lỗi `closed`.
- `confirmedOn` không ở tương lai. Mốc hệ thống (`approvedAt`, `signedAt`, `handedOverAt`) vẫn là lúc bấm; ngày khách đồng ý chỉ hiện kèm.
- Đợt thanh toán: 1 lần bấm đi `due → client_paid → confirmed` trong 1 transaction.
- Lưu ai bấm, lúc nào. Khách đã liên kết thấy nhãn "Thợ xác nhận thay, ngày …" ở đúng mục đó và trong PDF.
- **Thợ sửa báo giá đã gửi (hung chốt 24/12):** báo giá `sent` có nút **"Sửa"** cho thợ, không cần `onBehalf`. Bấm → hỏi xác nhận "Bản đã gửi sẽ không duyệt được nữa" →
  1 transaction: bản cũ `sent → revision_requested` (ghi `revisedBy: contractor`), tạo version mới `draft` rồi mở ra sửa. Bản cũ vẫn xem lại được.
- Đánh giá thợ, yêu cầu bảo hành, từ chối, ghi lỗi: vẫn chỉ khách.

## 5. Các bước (mỗi bước 1 commit, theo thứ tự)

### Phần A: chụp ảnh (gộp vào `main` riêng được)

**[1] Gateway: cập nhật ngày có ảnh theo việc**
- Migration `0034_progress_day` (`0033` do nhánh `feature/B4-drawing-takeoff` giữ, để trống): `progress_updates` thêm
  `work_date date`, `workers int CHECK (workers BETWEEN 0 AND 100)`, `photo_tags jsonb NOT NULL DEFAULT '[]'`. Bản cũ `work_date` null → đọc ra ngày của `created_at` giờ Việt Nam.
- `ProgressBody`: `lines` mặc định `[]`; thêm `workDate?` (≤ hôm nay), `workers?`, `photoTags?: [{ photoId, lineIndex?, taskId?, stage: 'before' | 'during' | 'after' }]`.
  Phải có ít nhất một trong: `lines`, `note`, `workers`, `photoIds`. `photoTags` chỉ trỏ tới id có trong `photoIds`; tối đa một trong `lineIndex`, `taskId`. `taskId` ở bước này trả 400, mở ở [6].
- `updateProgress`: `lines` rỗng → chỉ ghi nhật ký, giữ `overallPct`, **không** gọi estimator, **không** chuyển `contracted → in_progress`. Cho lưu không đổi % ở cả `acceptance`; có `lines` thì giữ điều kiện cũ.
- `getProgress`: `history[]` thêm `workDate`, `workers`, và mỗi ảnh có `lineIndex`, `taskId`, `stage`.

**[2] Flutter: chụp ảnh và lưu không cần đổi %**
- `photo_attach.dart`: thêm `PickPhotos? camera` (`pickImage(source: camera)`), nút "Chụp ảnh" cạnh "Chọn ảnh". Chỗ khác đang dùng `PhotoAttachField` mà không truyền `camera` thì giao diện giữ nguyên.
  Chụp xong một tấm thì hiện "Chụp tiếp". Web không có camera: ẩn nút chụp. Quyền bị từ chối → toast, vẫn chọn ảnh được.
- iOS: `ios/Runner/Info.plist` trên `main` chưa có `NSCameraUsageDescription` (kiểm 24/12). Có thư mục `ios/` thì thêm, thiếu là app iOS tắt ngay khi mở camera.
- `ProgressTab`: chọn Việc và nhãn cho ảnh; nút Lưu bật khi có thay đổi %, ghi chú hoặc ảnh; nhật ký hiện nhãn ảnh và tên việc.
- Nhắc chụp ảnh Xong khi lưu một việc lên 100 %.

### Phần B: thợ xác nhận thay khách

**[3] Gateway**
- `shared/on-behalf.ts`: `OnBehalfInput` (zod) và `resolveConfirmer(store, user, projectId, onBehalf)` trả `{ project, onBehalf? }` theo quy tắc mục 4. Một chỗ duy nhất, 4 service gọi vào.
- Migration `0035_on_behalf`: cột `on_behalf jsonb` cho `quotes`, `change_orders`, `milestones`, và cho `projects` tên `handover_on_behalf`.
- Route `approve` (báo giá, phát sinh), `pay`, `handover` nhận thêm vai trò thợ. `reject`, `request-revision` giữ chỉ khách. `revise` nhận thêm báo giá `sent` của thợ theo quy tắc mục 4; hai người bấm cùng lúc (khách duyệt, thợ sửa) thì chỉ một bên thành công, bên kia 409.
- Ảnh bằng chứng: báo giá, phát sinh, bàn giao nhận kind `handover`; đợt thanh toán nhận `payment`.
- `snapshotOf` **không** thêm `onBehalf`: mã khoá báo giá cũ và mới giữ nguyên cách tính.
- PDF báo giá, biên bản bàn giao: thêm "(thợ xác nhận thay, khách đồng ý ngày …)".

**[4] Flutter**
- `common/widgets/on_behalf_dialog.dart`: ngày khách đồng ý (mặc định hôm nay), ghi chú, ảnh. Dùng cho cả 4 chỗ.
- Nút phụ kiểu viền: báo giá `sent` "Khách đã duyệt" và "Sửa", phát sinh `sent` "Khách đã duyệt", đợt `due | overdue` "Đã nhận tiền", dự án `acceptance` "Khách đã nhận bàn giao". Nhãn "Thợ xác nhận thay" ở cả hai phía.

### Phần C: tính lịch và báo giá

**[5] Estimator: `POST /schedule/plan`, `POST /schedule/shift`**
- `schedule.py` thuần, không đụng DB. `plan` nhận `{ start_date, workers, work_sunday, lines: [{ index, norm_code, labor: [{ quantity, unit }], days?, workers? }], free_tasks: [{ id, name, days, kind: work|wait }], order? }`,
  trả `{ tasks: [{ ref, start, end, work_days, labor_cong, basis }], end_date }`. Gateway chỉ chuyển nguyên dòng nhân công của dự toán, estimator cộng công (luật 1). Nhóm việc tra từ catalog theo `norm_code`. `ref` là `line:<index>` hoặc `free:<id>`. `order` thiếu hoặc thừa ref → 422.
- `shift` nhận danh sách việc, việc vừa đổi, ngày mới → trả các việc phải dời.
- `data/schedule/trade-order.json` + nạp trong `catalog.py`. Test bắt buộc mọi nhóm trong `works.json` có thứ tự.

**[6] Gateway: lịch**
- `QuoteTerms.schedule?: { workers, workSunday, order?, days?: Record<ref, n>, freeTasks[] }`, để **tuỳ chọn** nên báo giá cũ và mã khoá của nó không đổi. Tối đa 50 việc tự thêm.
- Migration `0036_schedules`: `schedules` (1 dòng / dự án: `quote_id`, `work_sunday`, `workers`, `created_by`) và `schedule_tasks` (`kind: line | free | change_order`, `line_index?`, `change_order_id?`, `name`, `start_date`, `end_date`, `workers`, `labor_cong numeric?`, `day_kind: work | wait`, `basis`, `done_at?`, `sort`).
  Khoá duy nhất `(schedule_id, line_index)` và `(schedule_id, change_order_id)`. Thêm vào `memory-store`, `pg-store`.
- Route (module `schedule/`):

| Route | Ai | Việc |
|---|---|---|
| `POST /v1/quotes/:id/schedule-preview` | T | Tính thử, không ghi. Báo giá `draft` hoặc `approved`. |
| `GET /v1/projects/:id/schedule` | T, KH | Lịch kèm %, tình trạng, `unscheduledChangeOrders`. Chưa có → `{ schedule: null }`. |
| `POST /v1/projects/:id/schedule` | T | Lưu bản nháp thợ đã sửa. Mọi dòng báo giá có đúng 1 thanh. Đã có lịch → 409. |
| `POST /v1/projects/:id/schedule/tasks` | T | Thêm việc tự thêm hoặc phát sinh đã duyệt. |
| `PATCH /v1/schedule-tasks/:id` | T | `start`, `end`, `workers`, `name`, `done`, `shiftFollowing`. Đổi `workers` mà không gửi `end` → tính lại từ công. |
| `DELETE /v1/schedule-tasks/:id` | T | Chỉ việc tự thêm. |

- Sửa được khi `contracted | in_progress | acceptance`. `shiftFollowing` ghi mọi việc trong 1 transaction, trả cả lịch mới.
- `photoTags.taskId` hoạt động từ bước này. Xoá việc tự thêm → ảnh giữ lại, thành ảnh chung.

**[7] Flutter: ngày làm trong báo giá**
- Mục "Thời gian thi công dự kiến": ngày bắt đầu, số thợ, "Làm cả Chủ nhật" → gọi preview (chờ 400 ms sau lần gõ cuối) → danh sách việc + số ngày + ngày xong. Nút "Dùng ngày xong này" điền vào ô Kết thúc. **Không tự ghi đè** ngày thợ đã nhập tay.
- "Thêm việc": tên, số ngày, kiểu Việc làm / Chờ, chèn sau việc nào. Dòng chữ "Việc có tính tiền thì thêm trong Dự toán". Kéo để đổi thứ tự.
- Preview lỗi → hiện lỗi tại chỗ, vẫn lưu và gửi báo giá được.

### Phần D: biểu đồ

**[8] Flutter: `features/schedule/` xem biểu đồ**
- `domain/schedule_geometry.dart` thuần (ngày ↔ px, làm tròn, vùng chạm), test riêng. `presentation/schedule_chart.dart` vẽ bằng `CustomPainter` cho lưới và widget cho thanh để có nhãn trợ năng.
- Chuyển `ProgressTab` sang `features/schedule/presentation/progress_tab.dart`, `project_detail_screen.dart` trỏ sang.
- Trang một ngày, trang một việc như mục 1.

**[9] Flutter: tạo lịch và kéo**
- Màn "Tạo lịch": nạp `terms.schedule`, thiếu ngày bắt đầu hoặc số thợ thì hỏi trước; hiện biểu đồ nháp, kéo sửa tại máy; "Dùng lịch này" mới gọi `POST`. Thoát giữa chừng → hỏi bỏ thay đổi.
- Kéo dời, kéo mép, hộp hỏi dời việc sau, hoàn tác khi lỗi, "Thêm việc", thẻ "Phát sinh #n chưa có ngày làm" + nút thêm vào lịch.

**[10] Chạy thật và docs**
- Chạy app với dự án mẫu: báo giá có ngày → thợ bấm Khách đã duyệt → tạo lịch → kéo trễ 2 ngày, dời việc sau → chụp ảnh → 100 % → bàn giao. Ảnh màn hình thợ và khách vào báo cáo.

## 6. Test bắt buộc
- **Estimator:** báo giá chỉ có 1 việc ốp → đúng 1 thanh, bắt đầu đúng ngày bắt đầu; 6,8 công, 2 thợ → 4 ngày; 10 dòng 0,2 công cùng bước, 2 thợ → 1 ngày; bắt đầu Chủ nhật → sang thứ Hai; công tắc Chủ nhật; việc Chờ qua Chủ nhật; dòng không có công; `order` sai → 422; dời việc sau bỏ qua việc đã xong và việc song song; đủ nhóm trong `trade-order.json`; tiền tố dài thắng.
- **Gateway:** lưu chỉ ảnh khi `contracted` không đổi trạng thái và %; `workDate` tương lai → 400; body rỗng → 400; tag trỏ ảnh lạ → 400; bản cũ vẫn đọc được. Thợ duyệt thay thiếu `onBehalf` → 400; thợ dự án khác → 404; khách gửi `onBehalf` → 400; đợt `upcoming` không xác nhận được; thợ Sửa báo giá `sent` → bản cũ không duyệt được nữa, có đúng 1 nháp mới; Sửa bản `approved` → 409; `verify` báo giá cũ vẫn `intact`. Lịch: khách gọi route ghi → bị từ chối như các route chỉ thợ khác; tạo lịch lần hai → 409; thiếu dòng → 400, lỗi giữa chừng khi dời thì không ghi gì, thêm phát sinh chưa duyệt → 409, `getProgress` và đợt thanh toán **không đổi** khi sửa lịch.
- **Flutter:** hình học ngày ↔ px; kéo dời, kéo mép, cuộn không kéo nhầm; khách không có tay nắm; lỗi mạng thì thanh về chỗ cũ; lưu chỉ có ảnh; `PhotoAttachField` cũ không đổi giao diện; báo giá có ngày nhập tay không bị ghi đè.
- Cuối cùng chạy `scripts/test-all.ps1` và `pnpm test:pg`.

## 7. Docs (cùng commit với bước liên quan)
- `state-machines.md`: `sent → revision_requested` thêm T (nút Sửa); 4 bước thêm "T (thay KH, có `onBehalf`)"; đợt `due → client_paid → confirmed` khi thợ xác nhận thay.
- `business-table.md`: F1, E1, E5, F3, G2, H1. `business-flows.md`: thêm bước tạo lịch.
- ADR-0025 "Lịch thi công thanh màu" và ADR-0026 "Thợ xác nhận thay khách" (`0023` do nhánh đo bản vẽ giữ).
- `05-references/sources.md`: bỏ chữ "Gantt" khỏi "Không áp vào", ghi phần đã học từ OCE.
- `openapi.yaml`, `03-services/{gateway,estimator,mobile}.md`.

## 8. Tiêu chí xong
- [x] Chụp và lưu ảnh khi % không đổi; ảnh gắn đúng việc, đúng ngày; khách thấy.
- [x] Khách không dùng app: thợ đi hết từ gửi báo giá tới bàn giao, mỗi chỗ xác nhận thay đều có nhãn.
- [x] Báo giá gợi ý ngày xong, không ghi đè ngày nhập tay, bỏ trống vẫn gửi được.
- [x] Biểu đồ nháp hiện trước khi lưu; kéo dời, kéo mép, dời việc sau chạy (đã thử bằng cảm ứng giả lập trên web, **chưa thử điện thoại thật**).
- [x] Bấm một ngày thấy việc, số thợ, ghi chú, ảnh của ngày đó.
- [x] Báo giá, dự án, ảnh cũ mở được như trước; mã khoá báo giá cũ còn khớp; tiền và đợt thanh toán không đổi.

## 9. Ngoài phạm vi và điểm mở
**Ngoài phạm vi:** đường găng, nối phụ thuộc giữa việc, nhiều đội, lịch nghỉ lễ tự động, thời tiết, GPS, ảnh 360, ký khoá nhật ký, thông báo đẩy, AI gợi ý việc thiếu.

**Đã chốt với hung (24/12):** thợ có nút "Sửa" cho báo giá đã gửi; khách thấy hết ảnh.

❓ **Còn chờ:** trình tự ở mục 4 do Claude đề xuất, chưa có người biết nghề xem lại. Sửa được trong file dữ liệu, không phải sửa code, và thợ luôn đổi thứ tự được trên màn hình.

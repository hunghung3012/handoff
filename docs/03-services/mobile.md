# apps/mobile (Flutter)

## Chat trực tiếp E7a

`features/direct_chat` gồm repository HTTP, `ChatUnreadCubit` cho danh sách và số chưa đọc,
`DirectChatCubit` cho từng cuộc. Kênh `ChatRealtime` bắt đầu sau đăng nhập và dừng khi rời phiên.
Màn chat dùng các thành phần ở `common/widgets/chat/` cùng với chat AI. Khi mất kết nối,
màn chat hỏi tin mới mỗi 5 giây, danh sách làm mới mỗi 30 giây.

Chạy: `flutter run -d chrome` (test web) hoặc `flutter run` (máy thật).
URL gateway: `--dart-define=API_BASE_URL=http://localhost:8080` (mặc định như vậy). Android emulator dùng `http://10.0.2.2:8080`.

## Cấu trúc
```
lib/
  main.dart                 # khởi tạo DI rồi runApp
  src/
    app.dart                # MaterialApp.router
    common/                 # thành phần dùng chung (như app cũ): task/, widgets/, extension/, utils/ — README.md
    core/
      config/               # AppConfig đọc --dart-define
      di/                   # GetIt: đăng ký service, repository
      network/              # Dio + interceptor auth + ApiException
      storage/              # KeyValueStore: web dùng SharedPreferences, mobile có thể thay Isar
      router/               # go_router
      result/               # Result<T> (thành công / lỗi), giống result_dart app cũ
      maps/                 # bản đồ dùng chung (ADR-0008), import 'core/maps/maps.dart'
    features/
      <feature>/
        domain/             # model thuần, interface repository
        data/               # repository gọi API
        presentation/       # Cubit + screen + widget
```

## Luật
- Không dùng `dart:io` trong code chung (web không có). Ảnh giữ dạng bytes.
- Không EventBus. Màn hình nghe Cubit; dữ liệu chung nghe stream repository.
- Không tính tiền ở app. Hiển thị số từ gateway, format bằng `intl`.
- App luôn dùng tiếng Việt (`vi_VN`) cho hộp chọn ngày giờ, menu sao chép/dán và nhãn trợ năng của Flutter, bất kể ngôn ngữ máy.
  Lịch bắt đầu từ thứ Hai và báo giá giữ cách hiển thị ngày (`21/12/2026`) và tiền (`VND 32,972,895`).
- Dev auth: màn hình đăng nhập dev chọn vai (thợ/khách), gửi `X-Dev-User`.

## Thành phần dùng chung
`lib/src/common/` (theo `lib/src/common/` của app cũ), chi tiết ở `lib/src/common/README.md`:
- **Tác vụ chạy lâu** (tải ảnh, đo MoGe, tạo PDF, sau này: xuất file, đồng bộ…): bọc bằng
  `getIt<BackgroundTasks>().run('Nhãn', (onProgress) => repo.x(..., onProgress: onProgress), success: (v) => '…')`.
  Tự có: thanh mảnh màu chủ đạo trên cùng màn hình (chạy liên tục; theo % khi Dio báo được), SnackBar xong,
  SnackBar lỗi màu đỏ + "Thử lại". Không chặn thao tác; tác vụ vẫn chạy khi chuyển màn. Đừng tự hiện SnackBar lặp lại.
- **Tải dữ liệu cho màn** (`common/state/`): `AsyncLoader` + `AsyncView` — khung chờ khớp bố cục (chỉ hiện sau 150 ms),
  "rỗng" chỉ khi đã tải xong (có nút hành động), lỗi + Thử lại, có dữ liệu mà làm mới thì giữ nội dung (thanh trên
  cùng). Cache stale-while-revalidate (`SwrCache`, khoá theo dự án) xoá sau mỗi lần ghi. Nhiều request của 1 màn chạy
  song song. Chi tiết dự án chỉ dựng tab khi đã có dự án (trước đây tab dựng 2 lần → tải 2 lần).
- `AppShell` gắn 1 lần ở `MaterialApp.builder` (`app.dart`), màn hình không cần thêm widget.
- **AI trả lời dần** (`common/widgets/ai/`, ADR-0017): `AiProgressSteps`, `AiThinkingPanel`, `AiStreamingText`,
  `AiSkeletonTable` (khung xương bảng, tham số `rows` / `columns` / `action`), `AiSkeletonChoices`, `AiPendingSwitcher`.
  Dùng ở chat trợ lý (C5) và nhập vật liệu qua AI (C6).
- `context.toast('…')` cho báo ngắn tại chỗ; `downloadPdf(...)`, `vnd(...)` ở `common/utils`.
- Đang dùng: tải ảnh đo + AI đo (theo dõi tới khi job xong), logo hồ sơ thợ, tải PDF báo giá / hợp đồng / biên bản.
- **Tải file lên** (`common/upload/`): `UploadController` theo dõi từng file (chờ, đang tải %, xong, lỗi, huỷ),
  thử lại / huỷ từng file; `showUploadSheet` hiện ô ảnh xem trước + vòng %; cả lượt chạy qua `BackgroundTasks` nên
  thanh trên cùng hiện % tổng và có thông báo. Ảnh HEIC trên web không xem trước được → ô hiện tên file.
  Đang dùng: ảnh đo khu vực (đủ 2 ảnh → tự chạy AI đo), logo, ảnh vật liệu thợ nhập. Thử % rõ: DevTools → Network →
  Slow 3G.

## Vật liệu (C1)
`features/catalog/`: `CatalogRepository` (`/v1/catalog/*`, `/v1/me/materials`), `pickMaterial(context, resourceId:)`
→ `MaterialItem?` (màn "Chọn vật liệu"). `MaterialsTab` có Của tôi, Sở XD và Cửa hàng; `MaterialDetailScreen`
hiển thị ảnh, bảng thuộc tính, lịch sử giá và dự toán đang dùng. `MaterialFormDialog` dùng chung khi thêm hoặc sửa,
khóa ô giá khi thêm từ Sở XD. Tab Sở XD có nút chọn Đà Nẵng, Hà Nội, TP.HCM (C2 [3.3]). Mục Thị trường (C8, `features/market/`): 3 màn, chỉ gọi API khi bấm Tìm; `MarketFilter` lọc và sắp xếp trong app; mục xếp theo enum `MaterialsSection`.
Dự toán gửi `MaterialItem.toRef()` (chỉ id). Màn chọn hỗ trợ thêm mới và mở cửa hàng.
Chi tiết: [docs/01-requirements/features/c1-material-catalog.md](../01-requirements/features/c1-material-catalog.md).

## Công việc và dự toán TT38 (B1, C2, D2, E3, F3) [2.5]

- Trong Tổng quan, thợ đổi vùng giá bằng `PATCH /v1/projects/:id`. Danh sách thành phố lấy từ
  `/v1/profile-options`. Chọn tự động gửi `regionSource=address`. Dự toán đã lưu giữ nguyên giá.
- `WorkPickerScreen` dùng chung cho dự toán và phát sinh. Màn hình mở ở nhóm Hay làm, tìm sau 350 ms
  và đọc 30 việc mỗi trang từ `/v1/projects/:id/catalog/work-items`. Gõ tìm sẽ bỏ lọc Hay làm.
  Mỗi lựa chọn giữ khóa khu vực hoặc chung, bề mặt và `surfaces[].work`. Có thể chọn cả tường và trần.
  Việc không có bề mặt dùng `other` và mã định mức.
- `EstimateBuilderScreen` giữ thẻ khu vực chưa đo và thêm thẻ Việc chung. Bề mặt đã đo dùng diện tích
  xác nhận nếu thợ chưa sửa. Các dòng khác cần khối lượng dương, tối đa 1.000.000 và ba chữ số lẻ.
  App đổi dấu phẩy thành dấu chấm, gửi chuỗi và gọi preview sau 500 ms. Chỉ hiển thị kết quả mới nhất
  do estimator trả về. Phát sinh vẫn dùng quy tắc khối lượng F3.
- `work_detail_sheet.dart` hiển thị hao phí, nguồn và ghi chú giá. Thợ chọn sản phẩm theo `categoryId`
  hoặc ghi đè giá vật tư, công, máy kèm lý do. Một giá áp dụng cho cả ba mức. Khi áp đề xuất AI,
  ưu tiên mã thật, sau đó tìm hao phí đầu tiên cùng nhóm cho đề xuất cũ.
- Khi gửi báo giá gặp 409 `CONFLICT`, app đọc `GET /v1/estimates/:estimateId` vì `ApiException`
  chỉ giữ mã lỗi, thông báo và trạng thái. Nếu `result.estimatedResources` có dòng, thợ có thể mở
  đúng dự toán hoặc xác nhận gửi lại với `acknowledgeEstimated=true`. Khách không thấy nhãn nguồn giá.

## Ảnh tiến độ, ảnh nghiệm thu (F1, H1)
Ảnh được tải ngay lên dự án qua `ProjectPhotosRepository` và `PhotoAttachController`. Nút lưu tắt trong lúc
chọn hoặc tải ảnh. `PhotoThumbs` mở ảnh gốc khi chạm. Ghi lỗi / báo đã sửa dùng `kind=handover` (1 ảnh).

### F1 [2] Ghi nhật ký trong tab Tiến độ

- Khi dự án ở `contracted`, `in_progress` hoặc `acceptance`, thợ có thể lưu riêng ảnh, ghi chú hoặc số thợ (0–100).
  Ngày làm mặc định là hôm nay theo giờ Việt Nam, có thể chọn ngày trước đó. Chỉ chọn ngày chưa đủ để lưu.
  `PaymentsRepository.updateProgress` gửi `lines: []` nếu không đổi %, kể cả khi kéo thanh về mức cũ.
- `PhotoAttachField` nhận thêm `PickPhotos? camera`. Có camera thì hiện **Chụp ảnh** cạnh **Chọn ảnh**,
  sau lần chụp đầu hiện **Chụp tiếp**. Trình duyệt không liệt kê được camera thì chỉ hiện **Chọn ảnh**.
  Khi bị từ chối quyền chụp, app báo lỗi và vẫn cho chọn ảnh. Các màn không truyền `camera` giữ giao diện cũ.
- Tối đa 10 ảnh `kind=progress` mỗi lần lưu. Bên dưới ảnh, chọn **Việc** và **Trước / Đang làm / Xong**
  cho cả lượt. Chạm một ảnh để chỉnh riêng. App gợi ý dòng vừa sửa hoặc đang làm và mặc định **Đang làm**.
  Khi lưu, `photoTags` gắn từng `photoId` với `stage` và `lineIndex` của dòng tiến độ (từ 0).
  **Ảnh chung** bỏ `lineIndex`. Ảnh lỗi cần thử lại hoặc bỏ. Lưu lỗi vẫn giữ bản nháp.
- Khi lưu một dòng lên 100% mà chưa có ảnh **Xong** của dòng đó, app mời chụp hoặc chọn ảnh nếu
  không có camera. Ảnh này tự gắn đúng việc và nhãn **Xong**. **Để sau** vẫn lưu tiến độ.
  Thợ và khách xem ngày làm, số thợ, ghi chú, tên việc và nhãn ảnh trong nhật ký. Ảnh cũ thiếu nhãn
  vẫn xem được.

### F1 [4] Thợ xác nhận thay khách

Trong `common/widgets/on_behalf_dialog.dart`, thợ chọn ngày khách đồng ý (mặc định hôm nay theo giờ
Việt Nam, không chọn tương lai), nhập ghi chú và đính kèm tối đa 10 ảnh nếu cần. Hộp dùng chung
`PhotoAttachField` và phần dò camera với tab Tiến độ. Phải tải xong hoặc bỏ ảnh lỗi trước khi gửi.

| Màn hình và trạng thái | Nút của thợ | Loại ảnh |
|---|---|---|
| Chi tiết báo giá hoặc phát sinh theo hạng mục đang `sent` | Khách đã duyệt | `handover` |
| Đợt thanh toán `due` hoặc `overdue` | Đã nhận tiền | `payment` |
| Nghiệm thu `acceptance`, mọi lỗi đã đóng | Khách đã nhận bàn giao | `handover` |

- App gửi `onBehalf` gồm `confirmedOn` (YYYY-MM-DD), `note` và `photoIds` nếu có, qua cùng API với
  khách. Khách tự thao tác giữ nguyên cách gửi cũ. Đợt có `hasTransferRequest: true` chỉ dẫn thợ
  sang thẻ thanh toán trong tab Phát sinh để tránh ghi tiền hai nơi.
- Cả hai phía chạm nhãn **Thợ xác nhận thay, khách đồng ý ngày …** để xem ghi chú và ảnh.
  Gateway trả ảnh thu nhỏ và ảnh gốc có URL ký 1 giờ trong `onBehalf.photos`, riêng bàn giao
  trong `handoverOnBehalf.photos`. Ngày trên nhãn là ngày khách đồng ý, tách khỏi mốc hệ thống.
- Với báo giá `sent`, thợ bấm **Sửa** và xác nhận bản cũ sẽ không còn duyệt được. App gọi
  `POST /v1/quotes/{id}/revise` rồi mở phần chỉnh sửa bản nháp mới. Nếu trạng thái đã đổi (409),
  app báo lỗi và tải lại dữ liệu ở màn tương ứng.

## F1 [7] Ngày làm trong báo giá nháp

Trong **Thời gian thi công dự kiến**, thợ có thể chỉ điền hai mốc ngày như trước hoặc bỏ trống.
Khi có **Bắt đầu** và **Số thợ** từ 1 đến 100, `QuoteScheduleDraft` chờ 400 ms sau lần sửa cuối
rồi gọi `POST /v1/quotes/{id}/schedule-preview`. Đổi đầu vào hoặc mở phiên bản khác sẽ vô hiệu
hoá kết quả chưa về. Nếu tính thử lỗi, thợ có thể bấm **Thử lại** ngay tại chỗ hoặc tiếp tục lưu, gửi.

- `QuoteScheduleEditor` hiện ba việc đầu. Bấm **Xem tất cả** để mở danh sách dài. Dùng tay nắm
  để đổi thứ tự và nút − / + để chỉnh số ngày. Công và số ngày gợi ý lấy từ gateway.
- **Thêm việc** cho phép chèn việc không tính tiền vào đầu danh sách hoặc sau một việc đã chọn.
  **Việc làm** theo công tắc **Làm cả Chủ nhật**. **Chờ** tính cả ngày nghỉ. Thợ có thể xoá
  việc tự thêm. Giới hạn 50 việc tự thêm, 200 việc tổng cộng và 1 đến 3650 ngày mỗi việc nhập tay.
- Chỉ **Dùng ngày này** mới chép ngày xong gợi ý vào **Kết thúc**, kể cả khi ô còn trống.
  Khách chỉ thấy các mốc đã lưu. Khi có `terms.schedule` và đủ hai mốc, app cũng hiển thị số
  ngày làm trong khoảng này, tính cả hai đầu và bỏ Chủ nhật nếu thợ không làm Chủ nhật.
- Khi lưu, app gửi cấu hình trong `terms.schedule` nếu đủ ngày bắt đầu và số thợ. Xoá trống số thợ
  của nháp đã có cấu hình sẽ gửi `schedule: null` để xoá cấu hình. Khi bỏ qua trường này,
  gateway giữ cấu hình cũ. Khi gateway trả `removedRefs` hoặc
  `addedRefs`, app báo dự toán đã đổi, bỏ ref thừa trong `days` và `workersByRef`, đồng thời
  cập nhật `order` đã xếp theo danh sách mới.

`features/schedule/` chứa model dùng chung và `ScheduleRepository` cho sáu API tính thử, đọc,
tạo lịch và thêm, sửa, xoá việc. Sau khi xoá thành công, repository đọc lại lịch vì
`ApiClient.delete` chỉ trả kết quả thành công hoặc lỗi. Màn báo giá chỉ dùng API tính thử,
chưa tạo lịch dự án.

## F1 [8] Xem lịch và ghi nhật ký theo ngày

`features/schedule/presentation/progress_tab.dart` hiển thị lịch phía trên **Hoàn thành chung**.
Trước khi ký, app hiện thông báo của gateway. Nếu chưa có lịch, thợ thấy **Chưa có lịch thi công**,
khách thấy **Thợ chưa tạo lịch**. Nếu tải lịch lỗi, app cho thử lại và vẫn hiển thị tiến độ,
bộ soạn nhật ký và lịch sử theo quyền của người xem.

- `ScheduleGeometry` dùng mốc nửa đêm UTC cho trục ngày, lấy hôm nay theo giờ Việt Nam.
  **Ngày** rộng 36 dp mỗi ngày, **Tuần** rộng 12 dp. Cột tên cố định 112 dp, hàng cao 44 dp.
  `ScheduleChart` cuộn đến hôm nay, giữ đầu ngày khi cuộn dọc và giới hạn chiều cao ở 55% màn hình.
  Chủ nhật nền xám, hôm nay có vạch xanh. Mỗi hàng có nhãn trợ năng gồm tên, khoảng ngày, % và
  tình trạng. Khi có việc phát sinh, app tra số thứ tự theo `changeOrderId` để ghi **PS #n**.
- Bấm đầu cột hoặc **Hôm nay** để xem việc có khoảng ngày bao gồm ngày đó. Ngày tương lai chỉ
  hiện việc. Khách chỉ xem. Thợ dùng `ProgressJournal` chung với tab chưa có lịch để ghi số thợ,
  ghi chú và ảnh. Nhật ký gửi ngày đã chọn trong `workDate`. Trang ngày lọc lịch sử theo cùng ngày.
- Dòng báo giá gửi % qua `updateProgress` khi đang thi công. Thả thanh ở 100% sẽ nhắc chụp nếu
  chưa có ảnh **Xong**. Khi nghiệm thu, thợ vẫn ghi được nhật ký nhưng không sửa % dòng báo giá.
  Ô **Xong** của việc tự thêm và phát sinh gọi `PATCH /v1/schedule-tasks/{id}` riêng.
  Nếu chỉ đổi các ô này, app không ghi nhật ký rỗng. Khi một yêu cầu lỗi, thử lại sẽ bỏ qua
  các ô đã lưu thành công.
- Ảnh của dòng báo giá dùng `lineIndex`, việc tự thêm hoặc phát sinh dùng `taskId`, ảnh chung bỏ cả hai.
  Bấm thanh hoặc tên việc để xem ngày, số thợ, % và ảnh theo ngày làm rồi theo thời điểm ghi.
  `BeforeAfterSlider` ghép ảnh **Trước** cũ nhất với ảnh **Xong** mới nhất của cùng việc.

## F1 [9] Tạo lịch và kéo thanh

- **Tạo lịch** (`CreateScheduleScreen`): lấy `terms.startDate` và `terms.schedule` của báo giá đã duyệt, thiếu thì hỏi.
  Biểu đồ nháp nằm trong bộ nhớ, chỉ **Dùng lịch này** mới gọi `POST`. Đổi số thợ hoặc ngày sau khi đã kéo thì hỏi trước
  khi xếp lại. Nhận 409 vì đã có lịch thì mở lịch đó.
- **Kéo** (`schedule_drag.dart`): bấm thanh để chọn, nhấn giữ thân thanh để dời, kéo hai tay nắm để đổi độ dài. Vuốt thường
  vẫn cuộn. Kéo tới mép thì tự cuộn. Sửa bằng ô nhập qua **Sửa ngày**. Khách bấm thanh chỉ xem chi tiết.
- **Dời việc sau** (`schedule_shift.dart`): cùng luật với estimator `/schedule/shift`, dùng để đếm việc bị dời và xếp nháp. Bộ ca
  test lấy từ `services/estimator/tests/test_schedule.py`, sửa một bên phải sửa cả hai. Lịch đã lưu vẫn do gateway tính,
  app gửi một `PATCH` kèm `shiftFollowing`, lỗi thì trả thanh về chỗ cũ.
- Trang của hôm nay có thêm nhóm **Việc đang chậm**. Mức **Tuần** chỉ ghi ngày thứ Hai.
- Tên việc bắt đầu bằng bề mặt ("Trần: Sơn … · Phòng khách") do gateway đặt.

## Xem trước vật liệu (C3)
`features/previews/`: `PreviewsRepository` (`/v1/retexture/textures`, `/v1/projects/{id}/previews`, `waitDone`),
`PreviewScreen` mở từ thẻ khu vực ("Xem trước vật liệu", thợ và khách, khi khu vực có ảnh). Chọn 1 ảnh + mẫu cho
sàn / tường / trần → tác vụ nền tới khi job xong → `BeforeAfterSlider` (common/widgets) kéo vạch so trước/sau;
danh sách "Đã thử" của khu vực. Ảnh mẫu tải thẳng từ gateway (`API_BASE_URL` + `imageUrl`, public).
Ảnh `kind=preview` không hiện ở dải ảnh của thẻ khu vực.

## Tình trạng phòng (B6)
`features/room_conditions/`: `RoomConditionsRepository` (`/v1/projects/{id}/room-conditions`,
`/v1/projects/{id}/rooms/{roomId}/condition[/photos|/findings|/confirm]`, `/v1/room-condition-photos/{id}/retry|remove`).
- `RoomConditionTile` + `openRoomCondition`: khối "Tình trạng tường" trong thẻ phòng ở tab Khu vực (`RoomsTab`), mỗi
  phòng hiện ảnh nhỏ viền đỏ nếu có lỗi, % khi đang phân tích, chip lỗi đang tick, đã / chưa xác nhận (khách chỉ
  thấy khi phòng đã có ảnh). Hỏi lại mỗi 2 giây khi còn phòng đang chạy.
- `RoomConditionsSummary` (`conditionsSummaryText`): thẻ tóm tắt 1–2 dòng ngay trên hàng nút "Chat AI" ở tab Dự
  toán (`EstimatesTab`), hỏi lại mỗi 2 giây khi còn phòng đang chạy. Quy tắc chuỗi: chưa phòng nào có ảnh → "chưa
  khảo sát"; có lỗi đang tick → tối đa 2 lỗi / phòng (`+N`) và tối đa 2 phòng (`+N phòng có lỗi`), không có lỗi tick
  → "không thấy lỗi rõ"; ghép thêm số phòng đang phân tích và số phòng chưa xác nhận (tô cam). Nút "Chi tiết"
  chuyển sang tab Khu vực.
- `RoomConditionController` (dùng chung 2 màn): chọn ảnh → tải từng ảnh lên kind `survey` → gửi đánh giá → hỏi lại
  mỗi 1,5 giây tới khi hết `running` (lỗi của ảnh xong trước hiện trước); tick, xác nhận, thử lại, bỏ ảnh.
- `RoomConditionScreen`: thanh %, dải ảnh (bấm: xem / phân tích lại / bỏ), danh sách lỗi có ô tick (mặc định tick),
  nút Xác nhận ở đáy. `FindingPhotosScreen`: vuốt ảnh có lỗi đó, khung + nhãn % theo ô lưới, ô "Giữ lỗi này".
- Màu cố định theo loại lỗi ở `domain/room_condition.dart` (`defectColors`), dùng chung chấm, khung, chip.
- Ảnh tình trạng là kind `survey`: tab Khu vực chỉ lấy ảnh `measure` (`photos(kind: 'measure')`) cho dải ảnh của thẻ
  và làm ảnh nguồn Xem trước vật liệu, nên ảnh chụp cận chỗ hư không lẫn vào (test `test/rooms_tab_test.dart`).
- Test: `test/room_condition_test.dart` (unit test `conditionsSummaryText`, thẻ tóm tắt tab Dự toán, khối tình trạng
  tab Khu vực cho thợ / khách, trang tình trạng 1 phòng).

## Bộ khung chat AI + nhập vật liệu qua AI (C6, ADR-0020)
- `common/widgets/ai/chat/`: `AiChatScaffold`, `AiMessageBubble`, `AiQuestionBlock` (chọn 1 / nhiều, "Khác…" gõ ở ô
  dưới, chữ có `source_ref` gạch chân bấm được, màu theo mức), `AiComposer` (📎, dải file đang tải, thanh "Trả lời: …"),
  `AiLiveTurn` (bước / suy nghĩ / chữ chạy / khung xương; sự kiện `blocked` xoá phần đã lỡ hiện, chỉ để câu từ chối),
  `AiResultCard`, `AiSystemNote`, `AiTypingIndicator`.
- `features/catalog/presentation/import/`: "Nhập qua AI" tạo phiên rỗng → `AiImportScreen` (vào chat ngay, panel
  `ImportUploadPanel` mở sẵn, chọn nhiều file / "Chụp bảng giá giấy"; `AiImportController` giữ phiên, file, lượt AI).
  Nút tài liệu (số file) → `ImportDocumentsScreen` (lưới 2 cột) → `ImportDocumentDetailScreen` (bảng theo sheet, cuộn
  tới dòng + tô sáng khi mở từ câu hỏi, ô ảnh chụp chưa chắc tô vàng; ảnh / PDF phóng to + mở bản gốc).
  Phiên dở: thẻ "Tiếp tục" + `ImportSessionsSheet` (Đang dở / Đã nhập, xoá). Test: `test/materials_manager_test.dart`,
  `test/ai_chat_kit_test.dart`.

## Trợ lý AI vật liệu (C5)
`features/assistant/`: `AssistantChatScreen`, `ProposalEditorScreen`, `ProposalsTab` (khách xem bản đã chốt).
- C6 [6]: màn chat dùng bộ khung chat AI chung (`AiChatScaffold`, `AiMessageBubble`, `AiQuestionBlock`, `AiComposer`,
  `AiLiveTurn`, `AiResultCard`), cùng giao diện với nhập vật liệu qua AI. Câu hỏi ở tin AI cuối: chip chọn / bỏ chọn
  (`Question.multi`), `"Khác…"` gõ ở ô nhập dưới cùng (ghi trả lời cho câu đó, chưa gửi), nút `"Gửi trả lời (x/y)"`
  gửi gộp (câu chưa chọn ghi `"(chưa trả lời)"`). Riêng `confirm_brief` và `image` bấm là gửi ngay. Dòng 📍 vị trí là
  `header` của `AiComposer`, 📎 gửi ảnh. Bị chặn ngoài phạm vi (`blocked`) thì bubble tạm chỉ còn lời từ chối.
  `InquiryAnswerForm` cũ đã bỏ. Test: `test/assistant_test.dart`.
- Trả lời dần (ADR-0017): `AssistantTurnController` nghe `ChatRealtime` (socket dùng chung, lọc `assistant.*` +
  `conversationId`, bỏ `seq` cũ / lượt khác). Lúc chờ, chỗ 3 chấm đổi thành bubble tạm: `AiProgressSteps` →
  `AiThinkingPanel` → `AiStreamingText` → `AiSkeletonTable` / `AiSkeletonChoices` (khi có `pending`); response về thì
  tin thật hiện dần đúng chỗ đó. Chưa có sự kiện / mất WS: 3 chấm như cũ. Widget dùng chung ở `common/widgets/ai/`.
  Test: `test/assistant_stream_test.dart`, `test/ai_widgets_test.dart`.

## Cửa hàng vật tư (C7)
`features/shops/`: mục "Cửa hàng" trong tab Vật tư, chỉ dựng khi mở lần đầu (xin quyền vị trí, tốn lượt Serper).
`ShopsRepository` (`/v1/shops/keywords`, `GET /v1/shops/search`). `ShopsScreen`: tâm = GPS, lỗi GPS → dự án đầu tiên có
toạ độ (không thì tâm mặc định) + ghi chú; nút "Đổi": GPS / từng dự án có toạ độ / chọn trên bản đồ. Tick sẵn từ khoá
`default` (3 từ), tick thêm / bỏ tick / gõ thêm (≤ 5). Đầu danh sách ghi bán kính, số tiệm bị ẩn khi vượt giới hạn. Thẻ: km, sao + lượt (Google), loại, địa chỉ, giờ hôm nay, nút Gọi (tắt khi không
có SĐT), Chỉ đường (`Shop.mapsUri`). Sắp "Gần nhất" / "Đánh giá cao" (`sortShops`, ≥ 5 lượt lên trước).
Nút lưu (bookmark) trên thẻ → `SavedShopsRepository` (`/v1/me/saved-shops`); nút "Đã lưu (N)" xem lại tiệm quen
(ghi chú riêng, gọi, chỉ đường, không tốn lượt Serper). "Nhập vật liệu" mở `MaterialFormDialog` (catalog) điền sẵn nhà
cung cấp, SĐT + địa chỉ, nhóm theo `category` của từ khoá. `MaterialFormDialog` có nút chọn nhà cung cấp từ đại lý đã
lưu (`pickSavedShop`). Giờ mở cửa: `ShopHours` (chấm xanh / đỏ, bấm cả dòng xổ lịch Thứ 2 → CN, hôm nay tô đậm),
vẽ thẳng `openNow` / `todayHours` / `weeklyHours` của gateway, không tự tính thứ. Test: `test/shops_test.dart`.

## Bản đồ
Module `lib/src/core/maps/` (import `core/maps/maps.dart`), đăng ký sẵn trong DI:
| Thành phần | Dùng khi |
|---|---|
| `GeoPoint`, `Place`, `PlaceSource` | model vị trí, khớp kiểu `place` ở gateway (`Place.fromJson` / `toJson` / `tryParse`) |
| `MapConfig` | ảnh nền (Mapbox nếu có `MAPBOX_PUBLIC_TOKEN`, không thì OSM), kiểu `MAPBOX_STYLE`, tâm mặc định Hà Nội, `previewMaps` (`MAP_PREVIEW`) |
| `AppMap` | mọi bản đồ: `center` (tâm lúc mở), `markers: [MapMarker(p)]`, `interactive`, `zoomButtons`, `controller`, `onTap`, `onMoved`, `overlays`; tự ghi nguồn |
| `MapMarker(p, draggable:, onDrag:, onDragEnd:)` | ghim **gắn với toạ độ** (đầu nhọn neo đúng điểm, `pinAlignment`), phóng / kéo bản đồ không lệch |
| `pickLocation(context, initial:, startWithGps:, title:)` | chọn 1 địa điểm → `Place?`. Đổi điểm: chạm bản đồ, kéo ghim, tìm, GPS. Phóng / kéo bản đồ không đổi điểm; nút "Về ghim" căn lại |
| `PlacePreview(place:)` | thẻ địa chỉ + nút "Chỉ đường" (Google Maps); có bản đồ nhỏ chỉ khi `MAP_PREVIEW=true` |
| `LocationService` | vị trí hiện tại (xin quyền), ném `LocationFailure` có thông điệp tiếng Việt |
| `GeocodingRepository` | `reverse` / `search` qua gateway `/v1/geo/*` |

Ví dụ đã dùng: tạo dự án (`pickLocation`), chi tiết dự án (`PlacePreview`), hồ sơ thợ (vị trí văn phòng).

**Bản đồ chỉ bật ở màn chọn vị trí** (hung chốt 16/12/2026): ảnh nền Mapbox từ mạng máy dev mất 2,5–9 s mỗi ô, dải
bản đồ 120 px tải ~24 ô nên xám nhiều giây, làm màn chi tiết dự án trông như chưa tải xong. Thẻ `PlacePreview` vì vậy
mặc định không vẽ bản đồ. Code giữ nguyên; bật lại: `MAP_PREVIEW=true` trong `.secrets/local.env` (dev.ps1 truyền
`--dart-define MAP_PREVIEW=true`).

## Phiên đăng nhập
`SessionCubit` lưu phiên (ảo hoặc Firebase) trong máy kèm giờ đăng nhập; hết `SESSION_HOURS` (mặc định 10 giờ) thì
đăng xuất cả Firebase và về màn đăng nhập (cả khi đang mở app). Phiên lưu từ bản cũ (chưa có giờ đăng nhập) coi như hết
hạn. Gateway chặn cùng mốc (`SESSION_MAX_HOURS`, docs/03-services/gateway.md#xác-thực).
Thêm tính năng có vị trí: thêm trường `Place?` vào model, gọi `pickLocation` để chọn, `PlacePreview`/`AppMap` để hiện.
Test: truyền `geocoding`, `location`, `config` giả vào `LocationPickerDialog` / `AppMap` (xem `test/maps_test.dart`).
Không gọi `flutter_map`, `geolocator` hay URL Mapbox trực tiếp ngoài `core/maps`.
Không vẽ ghim bằng icon đè giữa màn hình: flutter_map phóng quanh con trỏ chuột nên tâm màn hình đổi → ghim "chạy".
Luôn dùng `MapMarker` (test hồi quy trong `test/maps_test.dart`, nhóm "ghim cố định theo toạ độ").

## Lấy lại từ app cũ (contruction-estimator)
Giữ: clean architecture theo module, Cubit, Dio, GetIt, Result, intl vi/en, Talker.
Bỏ: gọi Gemini từ client, tiền `double`, quantity `int`, EventBus, status tuỳ biến.
Có thể thêm sau: freezed + json_serializable, auto_route (cần build_runner).

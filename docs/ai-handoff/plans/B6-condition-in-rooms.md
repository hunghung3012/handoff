# Kế hoạch: đưa "Tình trạng tường" (B6) về thẻ phòng ở tab Khu vực, tab Dự toán chỉ còn thẻ tóm tắt

- Mã nghiệp vụ: B6 · Nhánh: `feature/B6-condition-in-rooms` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md): mỗi bước `[3.1]`, `[3.2]`, `[3.3]`, `[3.4]`, `[4]`, `[5]` là 1 commit,
  đánh dấu mã bước trong code, push nhánh, không merge, viết `reports/B6-condition-in-rooms.md`.
- **Phạm vi**: chỉ `apps/mobile/**` và 2 file docs ở mục 5. Không đụng gateway, vision, migration, API.
- `main` đã có fix `9f2ed81` (tab Khu vực chỉ lấy ảnh `kind == 'measure'`): giữ nguyên, không hoàn tác.

## 1. Mục tiêu (người dùng sẽ thấy gì)

- **Tab Khu vực**: mỗi thẻ phòng có thêm khối **"Tình trạng tường"**, nằm cùng chỗ với số đo và nút "Đo bằng ảnh" /
  "Xem trước vật liệu". Chụp ảnh tường, xem % phân tích, xem chip lỗi, mở trang tình trạng để tick / xác nhận đều
  làm ngay từ thẻ phòng.
- **Tab Dự toán**: bỏ mục to "Tình trạng phòng". Thay bằng **1 thẻ tóm tắt 1–2 dòng**, đặt **ngay trên hàng nút
  "Chat AI"**, ví dụ:
  `Hiện trạng tường: Phòng ngủ (Ẩm thấm, Nứt nhỏ) · 1 phòng chưa xác nhận   [Chi tiết]`
  Bấm "Chi tiết" thì chuyển sang tab Khu vực.
- Logic nghiệp vụ không đổi: AI dự toán vẫn chỉ đọc khu vực **đã xác nhận** (gateway lo, không sửa).

## 2. Hiện trạng code (đọc kỹ trước khi sửa)

| File | Đang làm gì |
|---|---|
| `lib/src/features/room_conditions/presentation/room_conditions_section.dart` | Mục "Tình trạng phòng" ở tab Dự toán. Có `_RoomRow` (1 dòng / phòng: ảnh nhỏ, %, chip lỗi, nhãn đã/chưa xác nhận), `_open()` dựng `RoomConditionController` rồi push `RoomConditionScreen`, `_load()` hỏi lại mỗi 2 giây khi còn phòng đang phân tích. Typedef `LoadRooms`, `UploadForRoom`. |
| `.../room_conditions/presentation/room_condition_screen.dart`, `room_condition_controller.dart`, `finding_photos_screen.dart`, `condition_widgets.dart` | Trang tình trạng 1 phòng + widget dùng chung (`ConditionThumbTile`, `ConditionProgressBar`, `defectColor`). **Giữ nguyên.** |
| `.../room_conditions/domain/room_condition.dart` | `RoomCondition` (`roomId`, `roomName`, `photoCount`, `progress` {running, percent}, `findings`, `checked`, `confirmed`, `needsConfirm`, `thumbs`, `empty`). `ConditionFinding.labelVi`, `.color`. |
| `.../room_conditions/data/room_conditions_repository.dart` | `list(projectId)` → `List<RoomCondition>` của cả dự án. |
| `lib/src/features/estimates/presentation/estimates_tab.dart` | `EstimatesTab` có tham số `conditions` (builder cho test) và hàm `_conditions(context)` dựng `RoomConditionsSection` (upload ảnh qua `ProjectPhotosRepository.upload(kind: 'survey', roomId:)`). Trong `build`, `?_conditions(context)` đứng đầu `ListView`, sau đó là hàng nút có `Key('open-assistant')` "Chat AI". |
| `lib/src/features/rooms/presentation/rooms_tab.dart` | `RoomsTab(projectId, canEdit)`. `_loader` tải phòng + ảnh. `_roomCard(Room r)`: tên, chip loại, ảnh, số đo, khối "Chờ xác nhận", rồi `Wrap` nút "Đo bằng ảnh" / "Nhập tay" / "Xem trước vật liệu". |
| `lib/src/features/projects/presentation/project_detail_screen.dart` | `enum _Tab {overview, rooms, estimates, …}`, `_goTo(ctx, tabs, _Tab.x)` chuyển tab bằng `DefaultTabController`. Dựng `RoomsTab` và `EstimatesTab`. |
| `test/room_condition_test.dart` | Test mục ở tab Dự toán (`'mục ngoài tab Dự toán…'`) + test trang tình trạng. |

## 3. Thiết kế

### 3.1 Tách phần dùng chung khỏi `room_conditions_section.dart`

Tạo file `lib/src/features/room_conditions/presentation/room_condition_tile.dart`:

- `class RoomConditionTile extends StatelessWidget`: chính là `_RoomRow` hiện tại, đổi thành public, tham số
  `({required String name, RoomCondition? cond, required VoidCallback onTap, required bool canEdit, bool showName = true})`.
  `showName = false` khi đặt trong thẻ phòng (thẻ đã có tên phòng): thay tên bằng tiêu đề nhỏ "Tình trạng tường".
  Giữ nguyên các `Key` đang có (`condition-percent`) để test cũ còn dùng được.
- Hàm `Future<void> openRoomCondition(BuildContext context, {required RoomConditionsRepository repo, required String projectId, required String roomId, required String roomName, RoomCondition? current, required UploadForRoom uploadPhoto, required bool canEdit})`:
  chuyển nguyên logic `_open()` (dựng controller, push `RoomConditionScreen`, `dispose` controller sau khi pop).
- Typedef `UploadForRoom` chuyển sang file này (hoặc `domain/`), export lại để chỗ cũ không gãy.

### 3.2 Tab Khu vực: khối tình trạng trong thẻ phòng (`rooms_tab.dart`)

- Thêm vào state: `Map<String, RoomCondition> _conds`, `Timer? _condPoll`.
- Tải: hàm `_loadConditions()` gọi `getIt<RoomConditionsRepository>().list(projectId)` **song song** với `_loader.load()`
  (không gộp vào `AsyncLoader` để lỗi tình trạng không làm hỏng cả tab). Lỗi → giữ `_conds` cũ, không chặn tab.
  Còn phòng nào `progress.running` → hẹn `Timer(2s)` gọi lại; `dispose` huỷ timer.
  Nếu `getIt` chưa đăng ký `RoomConditionsRepository` (một số test) → ẩn khối, không lỗi.
- Trong `_roomCard`, **sau** phần số đo / "Chờ xác nhận" và **trước** `Wrap` nút, thêm:
  `const Divider(height: 16)` + `RoomConditionTile(name: r.name, cond: _conds[r.id], canEdit: widget.canEdit, showName: false, onTap: () => _openCondition(r))`, bọc `Key('room-condition-${r.id}')`.
  - Phòng chưa có ảnh + `canEdit` → dòng "+ Chụp tình trạng tường" (giữ chữ hiện có của tile nếu hợp, hoặc đổi
    thành chữ này).
  - Phòng chưa có ảnh + không `canEdit` (khách) → **ẩn hẳn** khối.
- `_openCondition(Room r)`: gọi `openRoomCondition(...)` với `uploadPhoto` = copy y hệt lambda đang ở
  `EstimatesTab._conditions` (upload `kind: 'survey'`, `roomId: r.id`). Sau khi quay về: `_loadConditions()` và
  `_load()`. Ảnh khảo sát (`survey`) **không** hiện ở dải ảnh của thẻ (dải đó chỉ ảnh `measure`), chỉ hiện ảnh nhỏ
  trong khối tình trạng.

### 3.3 Tab Dự toán: thẻ tóm tắt (`estimates_tab.dart`)

Tạo `lib/src/features/room_conditions/presentation/room_conditions_summary.dart`:

- `class RoomConditionsSummary extends StatefulWidget` tham số `({required String projectId, required RoomConditionsRepository repo, required LoadRooms loadRooms, VoidCallback? onOpenRooms})`.
  Tải giống `_load()` cũ (phòng + tình trạng, hỏi lại 2 giây khi còn phòng đang chạy).
- Hàm thuần (để test dễ, đặt top-level, public): `String? conditionsSummaryText(List<(String id, String name)> rooms, Map<String, RoomCondition> conds)` trả chuỗi theo quy tắc:
  1. Không có phòng → `null` (ẩn thẻ).
  2. Không phòng nào có ảnh → `"Hiện trạng tường: chưa khảo sát"`.
  3. Ngược lại ghép các phần, cách nhau `" · "`:
     - Phòng có lỗi đang tick (`checked` không rỗng): `"Tên phòng (Lỗi 1, Lỗi 2)"`, tối đa 2 lỗi / phòng (thừa thì
       `", +N"`), tối đa 2 phòng (thừa thì thêm phần `"+N phòng có lỗi"`).
     - Không phòng nào có lỗi tick nhưng có ảnh → `"không thấy lỗi rõ"`.
     - Số phòng đang phân tích (`progress.running`) > 0 → `"N phòng đang phân tích"`.
     - Số phòng có ảnh mà `!confirmed || needsConfirm` > 0 → `"N phòng chưa xác nhận"`.
     - Tiền tố cả chuỗi: `"Hiện trạng tường: "`.
  Ví dụ đúng: `Hiện trạng tường: Phòng ngủ (Ẩm thấm, Nứt nhỏ) · 1 phòng chưa xác nhận`.
- Giao diện: `Container` viền mảnh như các thẻ khác của tab (nền trắng, bo góc, viền `ColorName.grayE8`), cao vừa
  1–2 dòng: icon `Icons.wallpaper_rounded` nhỏ + `Text(summary, maxLines: 2, overflow: ellipsis)` + `TextButton`
  `"Chi tiết"` (`Key('conditions-summary-open')`) gọi `onOpenRooms`. Có phòng chưa xác nhận → chữ phần đó màu cam
  (`defectColor('Stain')` như nhãn "Chưa xác nhận" cũ) để nhắc việc. `Key('conditions-summary')` cho cả thẻ.
  Không hiện ảnh, không hiện thanh %.
- `EstimatesTab`:
  - Thêm tham số `final VoidCallback? onOpenRooms;`.
  - Đổi tham số test `conditions` thành kiểu `Widget Function(BuildContext)?` (hoặc giữ tên, đổi kiểu).
  - `_conditions(context)` dựng `RoomConditionsSummary` thay cho `RoomConditionsSection`.
  - Trong `build`: bỏ `?_conditions(context)` ở đầu list; đặt nó **ngay trước** `Padding` chứa hàng nút có
    `Key('open-assistant')`. Khi `!canEdit` (không có hàng nút) vẫn hiện thẻ ở đầu list.
- `project_detail_screen.dart`: khi dựng `EstimatesTab`, truyền `onOpenRooms: () => _goTo(ctx, tabs, _Tab.rooms)`
  (dùng đúng `ctx`/`tabs` đang có ở chỗ dựng tab; đọc code để lấy đúng biến).

### 3.4 Dọn dẹp

- Xoá `room_conditions_section.dart` sau khi mọi chỗ đã chuyển sang `RoomConditionTile` / `RoomConditionsSummary` /
  `openRoomCondition`. `grep -rn "RoomConditionsSection" lib test` phải rỗng.
- Không đổi `RoomConditionScreen`, controller, repository, domain.

## 4. Test (bắt buộc, trong `test/room_condition_test.dart`, theo mẫu test sẵn có dùng `helpers/fake_api.dart`)

1. **Hàm tóm tắt** `conditionsSummaryText` (unit test, không cần widget):
   - 0 phòng → null; có phòng, không ảnh → "Hiện trạng tường: chưa khảo sát".
   - 1 phòng có 2 lỗi tick + chưa xác nhận → đúng chuỗi ví dụ ở 3.3.
   - 3 phòng có lỗi → chỉ nêu 2 phòng + "+1 phòng có lỗi"; phòng 3 lỗi → "(A, B, +1)".
   - Có phòng đang chạy → có phần "N phòng đang phân tích".
   - Có ảnh, không lỗi, đã xác nhận hết → "Hiện trạng tường: không thấy lỗi rõ".
2. **Tab Dự toán**: thấy `Key('conditions-summary')` nằm **trên** `Key('open-assistant')` (so `tester.getTopLeft(...).dy`);
   không còn `Key('room-conditions')`; bấm `Key('conditions-summary-open')` gọi `onOpenRooms`.
3. **Tab Khu vực** (`RoomsTab` với FakeApi: `GET /v1/projects/p1/rooms`, ảnh, `GET /v1/projects/p1/room-conditions`
   — mở `room_conditions_repository.dart` và `rooms_repository.dart` để lấy đúng đường dẫn):
   - Phòng có lỗi → thẻ phòng có `Key('room-condition-<id>')` hiện chip lỗi; phòng đang chạy hiện `%`.
   - Phòng chưa có ảnh + thợ → thấy "+ Chụp tình trạng tường"; vai khách (`canEdit: false`) → không thấy khối.
   - Bấm khối → mở `RoomConditionScreen` (tìm theo widget type).
4. Sửa / xoá test cũ `'mục ngoài tab Dự toán…'` cho khớp. Các test trang tình trạng giữ nguyên và phải xanh.
5. `flutter analyze` không lỗi / cảnh báo; `scripts/test-all.ps1` xanh.

## 5. Docs (cùng commit)

- `docs/03-services/mobile.md` mục "Tình trạng phòng (B6)": thay mô tả `RoomConditionsSection` bằng: khối
  `RoomConditionTile` trong thẻ phòng ở tab Khu vực (`openRoomCondition`), thẻ `RoomConditionsSummary` ở tab Dự toán
  (quy tắc chuỗi tóm tắt, nút Chi tiết → tab Khu vực). Cập nhật dòng test.
- `docs/01-requirements/business-table.md` dòng **B6**: thêm vào cột trạng thái "chụp / xác nhận ở thẻ phòng tab Khu
  vực, tab Dự toán chỉ tóm tắt".

## 6. Tiêu chí xong (người review sẽ kiểm từng dòng)

- [ ] Tab Khu vực: mỗi thẻ phòng có khối tình trạng tường, chụp → % → chip lỗi → mở trang tick / xác nhận được.
- [ ] Khách không thấy nút chụp; thấy khối chỉ khi phòng đã có ảnh.
- [ ] Tab Dự toán: chỉ 1 thẻ tóm tắt ≤ 2 dòng ngay trên "Chat AI", đúng quy tắc chuỗi, "Chi tiết" sang tab Khu vực.
- [ ] Không còn `RoomConditionsSection` trong `lib/` và `test/`.
- [ ] Không file nào ngoài `apps/mobile/**` và 2 file docs ở mục 5 bị sửa.
- [ ] `scripts/test-all.ps1` xanh, `flutter analyze` sạch.
- [ ] Nhánh `feature/B6-condition-in-rooms` đã push, **chưa merge**.

## 7. Ngoài phạm vi (không làm)

- Đổi API, gateway, model ViT, cách AI dự toán đọc tình trạng.
- Đổi giao diện trang `RoomConditionScreen` / `FindingPhotosScreen`.
- Thêm tính năng mới cho tab Khu vực ngoài khối tình trạng.

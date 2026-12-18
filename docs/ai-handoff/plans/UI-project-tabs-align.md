# Kế hoạch: Căn giữa tab chi tiết dự án khi bấm + căn lại thẻ khu vực

- Mã nghiệp vụ: UI (giao diện chung) · Nhánh: `fix/UI-project-tabs-align` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md).

## 1. Mục tiêu (người dùng thấy gì)
Màn chi tiết dự án (dải tab Tổng quan · Khu vực · Dự toán · Báo giá · Phát sinh…):
1. Bấm / di chuột / chọn 1 tab: ô sáng (hiệu ứng bấm) và gạch chân **ôm đều quanh chữ, chữ nằm giữa**. Hiện tại ô sáng
   lệch sang phải (chữ dính mép trái ô), gạch chân dài hơn chữ.
2. Thẻ khu vực (tab Khu vực): dòng "Tình trạng tường" — chữ "+ Chụp tình trạng tường" / % / nhãn trạng thái **sát lề
   phải** thẳng với nút bút sửa phía trên; hàng nút "Đo bằng ảnh · Nhập tay · Xem trước vật liệu" **thẳng lề trái** với
   chữ của thẻ (hiện bị thụt vào do padding mặc định của `TextButton`).
Không đổi màu, cỡ chữ, thứ tự tab, hành vi.

## 2. Phạm vi
Được sửa: `apps/mobile/lib/src/features/projects/presentation/project_detail_screen.dart` (chỉ khối `TabBar` ~dòng
385–412), `apps/mobile/lib/src/features/room_conditions/presentation/room_condition_tile.dart` (chỉ căn lề),
`apps/mobile/lib/src/features/rooms/presentation/rooms_tab.dart` (chỉ hàng nút ~dòng 327–341), test trong
`apps/mobile/test/` (`project_detail_test.dart`, `rooms_tab_test.dart`).
Không được sửa: theme chung (`common/theme/`), widget dùng chung khác, logic.

## 3. Hiện trạng code
| File | Đang làm gì |
|---|---|
| `project_detail_screen.dart` dòng ~390 | `TabBar(isScrollable: true, tabAlignment: TabAlignment.start, padding: EdgeInsets.symmetric(horizontal: UIConst.horizontalPadding.w), labelPadding: EdgeInsets.only(right: 28.w), indicatorWeight: 3, …)`. `labelPadding` **chỉ có bên phải** → vùng bấm / ô sáng mỗi tab = chữ + 28 px bên phải ⇒ chữ lệch trái trong ô; gạch chân mặc định (`indicatorSize: tab`) cũng dài cả 28 px thừa. `UIConst.horizontalPadding = 16`. |
| `room_condition_tile.dart` dòng ~70–95 | `Row[Expanded(AppText tên), Flexible(AppText '+ Chụp tình trạng tường'), …]`: `AppText` trong `Flexible` không ép căn phải nên chữ trôi vào giữa phần còn lại. |
| `rooms_tab.dart` dòng ~327 | `Wrap(spacing: 8, children: [TextButton.icon(...) …])`: `TextButton` có padding ngang mặc định ~12 px nên icon đầu thụt so với chữ phía trên. |

## 4. Các bước (mỗi bước 1 commit)

### [1] TabBar: chữ giữa ô bấm, gạch chân vừa chữ
Trong `TabBar` của `project_detail_screen.dart`:
- `labelPadding: EdgeInsets.symmetric(horizontal: 14.w)` (tổng khoảng cách giữa 2 chữ vẫn 28 như cũ).
- `padding: EdgeInsets.symmetric(horizontal: (UIConst.horizontalPadding - 14).w)` để chữ tab đầu vẫn thẳng lề trang như cũ.
- `indicatorSize: TabBarIndicatorSize.label` (gạch chân bằng chữ).
- `splashBorderRadius: BorderRadius.circular(8.r)` và
  `overlayColor: WidgetStatePropertyAll(ColorName.primary.withValues(alpha: 0.06))` để ô sáng bo nhẹ, nhạt, không còn ô
  xám vuông.
- Giữ nguyên các thuộc tính khác. 1 dòng doc comment `/// UI [1]: …` trên khối.
- Test widget (`project_detail_test.dart`, thêm 1 test): lấy `Rect` của chữ tab "Khu vực" (`tester.getRect(find.text(...))`)
  và `Rect` của `Tab` chứa nó (`find.ancestor(of: …, matching: find.byType(Tab))`) → khoảng cách trái ≈ phải (lệch ≤ 1 px).

### [2] Thẻ khu vực: căn lề dòng tình trạng + hàng nút
- `room_condition_tile.dart`: chữ "+ Chụp tình trạng tường" / "Chưa có" bọc `Align(alignment: Alignment.centerRight, …)`
  (hoặc `textAlign: TextAlign.right` nếu `AppText` hỗ trợ) để sát phải; `%` và nhãn trạng thái vẫn ở phải như hiện tại.
- `rooms_tab.dart` hàng nút: mỗi `TextButton.icon` thêm
  `style: TextButton.styleFrom(padding: EdgeInsets.symmetric(horizontal: 4.w), minimumSize: Size(0, 36.h), tapTargetSize: MaterialTapTargetSize.shrinkWrap)`;
  `Wrap(spacing: 12.w, …)`. Icon nút đầu thẳng lề trái với chữ "Đã xác nhận…" phía trên.
- Test (`rooms_tab_test.dart`): mép trái icon nút "Đo bằng ảnh" lệch mép trái chữ dòng "Đã xác nhận" ≤ 6 px; mép phải chữ
  "+ Chụp tình trạng tường" lệch mép phải thẻ nội dung ≤ 4 px (dùng `getRect`).

## 5. Test bắt buộc
Như từng bước; `flutter analyze` sạch; `scripts/test-all.ps1` xanh. Chụp màn hình tab Khu vực trước / sau (bấm vào tab
Khu vực) đính trong báo cáo.

## 6. Docs
Không cần (chỉ căn lề). Ghi trong báo cáo.

## 7. Tiêu chí xong
- [ ] Bấm tab nào chữ cũng nằm giữa ô sáng; gạch chân bằng chữ; tab đầu vẫn thẳng lề trang.
- [ ] Dòng tình trạng tường sát phải; hàng nút thẳng lề trái.
- [ ] Không đổi màu / cỡ chữ / hành vi; diff chỉ ở 3 file + test.
- [ ] test-all xanh, ảnh trước / sau trong báo cáo.

## 8. Ngoài phạm vi
Các màn khác có TabBar (đã dùng mặc định, không lệch), đổi kiểu tab sang dạng khác.

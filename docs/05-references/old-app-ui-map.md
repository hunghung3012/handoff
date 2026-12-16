# Bảng kiểm giao diện app cũ → Handoff

Giao diện Flutter của Handoff làm lại theo app cũ `tham_khao/contruction-estimator` (dự án cũ của hung), nhánh
`feature/UI-old-app-look` (12/2026). Bảng này liệt kê **đủ 103 file** giao diện của app cũ (`lib/src/module/*/presentation`
và `lib/src/common`) và chỗ tương ứng ở `apps/mobile/lib/src`.

Trạng thái:
- **Chép**: chép gần nguyên code (đổi import, bỏ l10n, chữ tiếng Việt).
- **Theo bố cục**: dựng lại đúng bố cục / màu / cỡ chữ của file cũ nhưng nối dữ liệu Handoff (gateway, estimator).
- **Không dùng**: không cần ở Handoff (lý do ghi kèm).
- **Để sau**: hung chốt làm sau (Hoá đơn, 16/12/2026).

## common/

| File app cũ | Handoff | Trạng thái |
|---|---|---|
| constants/ui_const.dart | common/constants/ui_const.dart | Chép |
| constants/api_endpoint.dart | (từng repository gọi gateway) | Không dùng: API khác (gateway Handoff) |
| data/currency.dart, data/measurement.dart | — | Không dùng: tiền chỉ VND số nguyên đồng, đơn vị do estimator trả |
| di/event_module.dart, event/*.dart (5 file) | — | Không dùng: cấm EventBus (AGENTS.md), tải lại bằng AsyncLoader / callback |
| extension/app_x.dart, markdown_x.dart | — | Không dùng: không có soạn thảo markdown |
| extension/context_x.dart | common/extension/theme_context_x.dart | Chép (bỏ `context.s` l10n) |
| extension/datetime_x.dart | common/extension/datetime_x.dart | Chép, định dạng dd/MM/yyyy |
| extension/double_x.dart, string_x.dart | common/extension/ | Chép |
| extension/optional_x.dart | common/extension/optional_x.dart | Chép (bỏ dartx) |
| mixin/cancelable_bloc.dart | common/state/async_loader.dart | Không dùng: Handoff đã có AsyncLoader |
| theme/*.dart (5 file) | common/theme/ + app_ui_scope.dart | Chép (bỏ injectable) |
| utils/app_dialog_helper.dart | common/widgets/app_cupertino_alert_dialog.dart, app_bottom_sheet.dart | Theo bố cục |
| utils/app_environment.dart, getit_utils.dart, global_bloc_observer.dart, logger.dart | core/config, core/di | Không dùng: Handoff có sẵn |
| utils/image_permission/gallery_permission_module.dart | common/upload | Không dùng: image_picker của Handoff |
| widgets/app_button.dart, app_circle_button.dart, app_text.dart, app_textfield.dart, app_cupertino_alert_dialog.dart | common/widgets/ | Chép |

## Dự án (module/project)

| File app cũ | Handoff | Trạng thái |
|---|---|---|
| project_tab/project_tab.dart | features/projects/presentation/projects_screen.dart | Theo bố cục (chip = 8 trạng thái cố định) |
| project_tab/widgets/filter_chip.dart, project_card.dart | projects/presentation/widgets/ | Chép |
| project_tab/widgets/status_bottom_sheet.dart | widgets/status_bottom_sheet.dart | Theo bố cục (không thêm/sửa/xoá trạng thái) |
| project_detail/project_detail_page.dart | projects/presentation/project_detail_screen.dart | Theo bố cục, tab theo nghiệp vụ Handoff |
| project_detail/widgets/overview_tab.dart | projects/presentation/overview_tab.dart | Theo bố cục |
| project_detail/widgets/client_selection_bottom_sheet.dart | clients/presentation/client_selection_sheet.dart | Chép |
| project_detail/estimate_widget/estimate_tab.dart | estimates/presentation/estimates_tab.dart | Theo bố cục |
| project_detail/estimate_widget/estimate_status_bottomsheet.dart | — | Không dùng: dự toán Handoff không có trạng thái (sửa = phương án mới) |
| project_detail/proposal_widget/proposal_tab.dart | quotes/presentation/quotes_tab.dart | Theo bố cục |
| project_detail/proposal_widget/proposal_status_bottomsheet.dart | quotes/presentation/quote_detail_screen.dart | Theo bố cục: trạng thái đổi bằng nút đúng vai (gửi / duyệt / yêu cầu sửa / từ chối) |
| project_detail/change_order_widget/change_order_tab.dart, change_order_bottomsheet.dart | change_orders/change_orders_tab.dart | Theo bố cục |

## Dự toán (module/estimate)

| File app cũ | Handoff | Trạng thái |
|---|---|---|
| estimate_detail_page.dart | estimates/presentation/estimate_detail_screen.dart | Theo bố cục (Convert To → Báo giá; footer theo mức giá) |
| widgets/category_card.dart, item_card.dart | trong estimate_detail_screen.dart | Chép bố cục |
| widgets/category_overlay.dart, item_overlay.dart, input_textfield.dart | — | Không dùng: dự toán Handoff do estimator tính, sửa tay dòng tiền vi phạm luật 1; lập lại ở estimate_builder_screen.dart |

## Chat AI (module/chat)

| File app cũ | Handoff | Trạng thái |
|---|---|---|
| chatting_page.dart | assistant/presentation/assistant_chat_screen.dart | Theo bố cục + luồng (lịch sử từ gateway) |
| widgets/message_bubble.dart, suggestion_chip.dart, typing_indicator.dart, location_widget.dart, bot_avatar.dart | assistant/presentation/widgets/chat_widgets.dart | Chép (thẻ estimate → thẻ vật liệu, không có tiền) |

## Báo giá (module/proposal)

| File app cũ | Handoff | Trạng thái |
|---|---|---|
| proposal_tab/proposal_tab.dart | quotes/presentation/quotes_screen.dart | Theo bố cục |
| proposal_tab/proposal_tab_widgets/proposal_card.dart | quotes/presentation/quote_widgets.dart | Theo bố cục |
| proposal_detail/proposal_detail_page.dart, proposal_app_bar.dart, proposal_tab_header.dart | quotes/presentation/quote_detail_screen.dart | Theo bố cục |
| proposal_edit_tab.dart, term_widget.dart | quote_detail_screen.dart (tab Báo giá) | Theo bố cục: tên, lời giới thiệu, ngày, mức giá, điều khoản |
| proposal_preview_tab.dart | quote_detail_screen.dart (tab Khách xem) | Theo bố cục |
| edit_tab_widgets/scope_of_work_widget.dart, scope_of_work_widgets/*.dart (2) | quote_detail_screen.dart `_ScopeOfWork` | Theo bố cục, chỉ xem (dòng lấy từ dự toán) |
| edit_tab_widgets/scrope_of_work_bottomsheet/*.dart (4) | — | Không dùng: sửa dòng báo giá = sửa dự toán rồi lập lại (luật 1, 8) |
| edit_tab_widgets/client_card.dart, client_selection_bottom_sheet.dart, company_card.dart | — | Không dùng: khách / thợ của báo giá là của dự án (in lên PDF từ hồ sơ) |

## Phát sinh (module/change_order)

| File app cũ | Handoff | Trạng thái |
|---|---|---|
| change_order_page.dart | change_orders/change_order_page.dart | Theo bố cục |
| widgets/add_change_order_item_bottom_sheet.dart | change_order_page.dart `_AddLineSheet` | Theo bố cục (công việc theo định mức thay cho dòng tự do) |
| widgets/change_order_item_card.dart | change_order_page.dart (dòng nền xám) | Theo bố cục |
| widgets/change_order_unit_selection_bottom_sheet.dart | — | Không dùng: đơn vị theo định mức của công việc |

## Khách hàng (module/client)

| File app cũ | Handoff | Trạng thái |
|---|---|---|
| client_tab.dart | clients/presentation/clients_screen.dart | Theo bố cục |
| widgets/client_card.dart, client_bottomsheet.dart, client_shimmer_card.dart | clients_screen.dart | Chép |

## Hoá đơn (module/invoice) — để sau

invoice_tab.dart, invoice_detail_page.dart, invoice_detail_tab.dart, invoice_detail_client_tab.dart và 13 file trong
`widgets/`: **Để sau** (hung chốt 16/12/2026). Handoff hiện có đợt thanh toán (tab Thanh toán), chưa có hoá đơn.

## Khác

| File app cũ | Trạng thái |
|---|---|
| module/term/presentation/term_page.dart | Không dùng: điều khoản là phần của báo giá (tab Báo giá) |

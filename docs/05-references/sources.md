# Nguồn tham khảo

Ký hiệu dùng trong toàn bộ docs:

| Ký hiệu | Nguồn | Ở máy hung | Lấy gì |
|---|---|---|---|
| **OCE** | github.com/datadrivenconstruction/OpenConstructionERP | `tham_khao/oce` | version/snapshot/lock báo giá, change order, progress → thanh toán đợt, retention, punch list, warranty, cổng khách (portal), estimate_basis, cutting optimisation, price_index, voice capture |
| **CWICR** | github.com/datadrivenconstruction/OpenConstructionEstimate-DDC-CWICR | `tham_khao/cwicr` | Định mức VN (TT 12/2021/TT-BXD, 4.299 mã, chỉ hệ số), cấu trúc công tác → tài nguyên, min/median/max |
| **CAC2** | github.com/hao206/Construction-AI-Copilot-2 | `tham_khao/cac2` | LLM không tự tính, người xác nhận, override giá, cảnh báo giá cũ, hạng chất lượng, so phương án |
| **App cũ** | contruction-estimator (Flutter, của hung) | `tham_khao/contruction-estimator` | Clean architecture, Cubit, Dio, Result, chuỗi estimate → proposal → change order → invoice, ProposalStatus + superseded, AI chat có "inquiry". **Toàn bộ giao diện Flutter** chép / dựng theo app cũ (12/2026), bảng kiểm từng file: [old-app-ui-map.md](old-app-ui-map.md) |
| **Đo phòng** | room_measure (của hung) | `D:\DATN\room_measure` | MoGe-2 đo D×R×C, marker ArUco, retexture đúng tỉ lệ, số liệu thực nghiệm |
| **BD3** | Kaggle `praveenkottari/bd3-dataset-for-building-defect-detection` | (tải trên Kaggle khi train) | 7 lớp ảnh khuyết tật tường (B6), chỉ dùng ảnh gốc, bỏ bản augmented. Xem [wall-condition-model.md](../03-services/wall-condition-model.md) |
| **MBDD2025** | Bộ ảnh khuyết tật công trình MBDD2025 (Kaggle, nhãn bounding box VOC) | (tải trên Kaggle khi train) | Cắt box `leakage` làm lớp `Dampness` (B6) |
| **Mới** | Đề xuất trong quá trình thiết kế | | Lời mời khớp SĐT/email đã xác thực, AI kiểm tra báo giá, truyền sai số đo sang tiền, đánh giá thợ |
| **Chat** | Chatwoot, Mattermost, flutter_chat_ui | Xem ADR-0015 | Cuộc theo cặp, tải ảnh trước khi gửi, gom tin và trạng thái gửi. Không lấy kênh nhóm hay thay giao diện chat AI |

## Ví dụ định mức (CWICR, đối chiếu văn bản gốc trước khi dùng)
AK.51240 lát nền, cho 1 m²: gạch 1,01 m²; vữa lót 0,025 m³; xi măng 0,8 kg; xi măng trắng 0,16 kg; VL khác 0,5%; nhân công 0,17 công; máy cắt 0,03 ca.

## Lịch thi công (F1, OCE)

Tham khảo OpenConstructionERP tại `b3cb6a9f`. Từ `GanttChart.tsx` học cách biểu diễn thanh
tính cả ngày cuối, kéo thân và hai mép. Từ `schedule/service.py` học cách chia công theo
số thợ, bỏ qua ngày nghỉ và xem trước khi lưu. `daily-diary` gợi ý nhật ký và ảnh theo ngày.
Handoff tự triển khai trình tự sửa nhà, cộng phần ngày cùng bước và dời các việc nối sau.

## Không áp vào
- LLM đoán đơn giá; key AI ở client; tiền `double`; tính tổng ở client (App cũ).
- ERP 194 module, BIM/IFC, kế toán (OCE).
- Khái toán theo m² sàn cả nhà, dữ liệu giả (CAC2).
- Cào giá sàn TMĐT.

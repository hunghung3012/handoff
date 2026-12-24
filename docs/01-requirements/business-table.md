# Bảng nghiệp vụ

P1 = bắt buộc để bảo vệ, P2 = nên có, P3 = có thời gian thì làm.
T = thợ, KH = khách, HT = hệ thống, AD = admin. N = gateway Node, PY = Python.
Cột **Trạng thái code**: `todo` / `wip` / `done` / `stub`. Cập nhật khi làm xong.

| Mã | Nghiệp vụ | Ai | Xử lý | Ưu tiên | Nguồn | Trạng thái code |
|---|---|---|---|---|---|---|
| A1 | Đăng ký/đăng nhập thợ: Google hoặc SĐT OTP | T | Firebase Auth + N gán role (bảng users), kiểm provider | P1 | App cũ | done (SĐT test chạy thật; Google cần bấm popup) |
| A2 | Hồ sơ thợ: tên, đơn vị, liên hệ, MST, logo (in lên PDF) | T | N + Cloudinary | P1 | App cũ | done (có khu vực giá mặc định cho dự án mới, chuyên môn; khách xem thẻ thợ) |
| A3 | Thêm khách hàng (tên, SĐT, email), chuẩn hoá, chống trùng | T | N | P1 | App cũ + Mới | done (danh bạ như app cũ: địa chỉ, ghi chú, sửa, xoá khách chưa có dự án; khách tự sửa tên thật + địa chỉ ở hồ sơ của mình) |
| A4 | Khách đăng nhập chỉ bằng SĐT OTP | KH | Firebase Auth, N chặn provider khác | P1 | Mới | done (số test chạy thật) |
| A5 | Tạo + khớp lời mời | HT | N | P1 | Mới, OCE portal | done |
| A6 | Chấp nhận / từ chối lời mời | KH | N ghi clientUid | P1 | Mới | done |
| A7 | Thu hồi / mời lại | T | N | P2 | Mới | done |
| A8 | Báo khách tải app (SMS/email) | HT | N | P3 | OCE magic link | todo |
| B1 | Tạo dự án gắn khách + khu vực, địa chỉ bản đồ / GPS, chọn vùng giá tự động hoặc thủ công | T | N + Geocoder (Mapbox/OSM) | P1 | App cũ | Gateway hỗ trợ regionSource, đổi vùng không đổi dự toán đã lưu. Bản đồ cần token Mapbox ở mạng chặn OSM |
| B2 | Chụp 2 ảnh + marker, lưu ảnh dự án | T | N → Cloudinary (ADR-0007), metadata Postgres | P1 | Đo phòng | done |
| B3 | Đo kích thước phòng | HT | PY vision /measure (MoGe-2, job nền) | P1 | Đo phòng | done (phong2 < 2%) |
| B4 | Xác nhận/sửa số đo, nhập tay | T | N + PY /geometry/areas | P1 | CAC2 | done |
| B5 | Trừ cửa/cửa sổ | T | N/PY | P2 | Đo phòng | done (nhập tay) |
| B6 | Nhận diện hiện trạng (tình trạng tường: nứt, ẩm, rêu, bong tróc…) | HT | PY vision /wall-condition (ViT-B/16 tự train, ADR-0012) + GW /v1/wall-condition/assess | P3 | Mới | done (chụp / xác nhận ở thẻ phòng tab Khu vực, tab Dự toán chỉ tóm tắt: ảnh khảo sát → % tiến độ → lỗi ≥ 60 % có tick → xác nhận → AI dự toán đọc; [spec](features/b6-room-condition.md); trang thử /dev/wall-condition) |
| C1 | Catalog vật liệu + màn chọn vật liệu, vật liệu thợ tự nhập | T, AD | PY materials (công bố giá → nhóm, quy đổi) + GW /v1/catalog | P1 | OCE, CWICR | done (271 sp / 10 nhóm, [spec](features/c1-material-catalog.md)) |
| C6 | Quản lý vật liệu trong tab Vật tư, lịch sử giá + nhập từ Excel / CSV / PDF có chữ theo mẫu hoặc qua AI | T | PY estimator (đọc file, kiểm giá) + PY assistant (ghép cột) + GW /v1/me/materials/imports | P2 | Mới | done (chưa OCR, ảnh chụp do AI đọc; nhiều file / phiên, bản gốc Cloudinary, phiên dở: [ADR-0020](../04-decisions/0020-ai-chat-kit-import-sessions-scope-guard.md); [spec](features/c1-material-import.md), [ADR-0013](../04-decisions/0013-ai-material-import-mapping.md)) |
| C7 | Tìm cửa hàng vật tư gần nhất (mục Cửa hàng trong tab Vật tư): quanh GPS / dự án / điểm chọn trên bản đồ, từ khoá mặc định trong file + gõ thêm, km, sao Google, gọi, chỉ đường; lưu đại lý quen, nhập vật liệu từ tiệm | T | GW /v1/shops/* (Serper Google Maps, haversine, cache 24 giờ) + /v1/me/saved-shops (bảng saved_shops) + `data/shop-search/keywords.json` | P2 | Mới | done ([ADR-0014](../04-decisions/0014-shop-search-serper.md)) |
| C8 | Giá thị trường (mục Thị trường trong tab Vật tư): tra giá trên mạng khi bấm Tìm, lọc trong app, lưu vào Của tôi. Chỉ tham khảo | T | GW /v1/market + PY /market/analyze | P2 | Mới | done (nút Nơi bán chưa lọc thật) |
| C2 | Chọn việc TT38 theo bề mặt hoặc nhập tay, ghi đè vật tư, công, máy có lý do | T | N + PY /catalog/work-items và /catalog/works | P1 | CAC2 | Gateway tra theo vùng dự án, giữ tám khóa cũ. Giao diện mới ở [2.5] |
| C3 | Xem trước (retexture) | T, KH | PY /retexture + GW /v1/projects/{id}/previews (job nền, ảnh trước/sau lên Cloudinary) | P1 | Đo phòng | done (mẫu bề mặt tổng hợp, chưa nối giá) |
| C4 | So sánh phương án | T, KH | PY /estimates/compare + GW /v1/projects/{id}/estimates/compare | P2 | CAC2 | done (thợ so 2–4 dự toán có tên theo dòng + tổng, 3 mức giá; khách xem qua báo giá) |
| C5 | AI gợi ý vật liệu | T | LLM lọc catalog | PY services/assistant (LLM + công cụ catalog) + GW /v1/.../assistant | Mới | done (chat trong Dự toán: hỏi kỹ + tóm tắt yêu cầu trước khi gợi ý (prompt 1.5.0) → gợi ý sản phẩm catalog → thợ sửa → **ảnh phòng thật AI lát lại** (chọn ảnh, AI liệt kê nội thất, chọn bề mặt / nội thất, vẽ nền, trước/sau, gõ yêu cầu chỉnh qua bộ lọc phòng; [ADR-0024](../04-decisions/0024-room-retexture-cockpit-image.md)) → áp vào dự toán / chốt cho khách xem; [ADR-0010](../04-decisions/0010-llm-provider-and-prompts.md); giao diện + luồng chat của app cũ, mở lại cuộc gần nhất, xem lịch sử) |
| D1 | Mapping bề mặt → mã định mức | AD | catalog.works + norms (TT 12/2021) | P1 | CWICR | done (58 mã AK, chưa đối chiếu gốc) |
| D2 | Tính BOQ + khoảng giá, lưu khối lượng đo hoặc nhập tay kể cả việc chung | HT | PY /quote/calc, N lưu | P1 | CWICR, OCE | Gateway lưu quantitySource và yêu cầu thợ xác nhận giá ước tính trước khi gửi báo giá |
| D3 | Hao hụt theo tối ưu cắt gạch | HT | PY | P2 | OCE | done (gạch sàn: số viên theo sơ đồ cắt khi biết D×R + kích thước viên; chưa tính vỡ, lát chéo, tường) |
| D4 | Markup: chi phí chung, lợi nhuận, VAT | T | PY | P1 | OCE, App cũ | done |
| D5 | Cảnh báo giá cũ | HT | PY | P2 | CAC2, OCE | done (cờ stale) |
| E1 | Lập báo giá từ dự toán, override có lý do. Sửa bản đã gửi tạo nháp mới và lưu bản cũ | T | N + PY | P1 | App cũ, CAC2 | done (nút Sửa trên bản đã gửi) |
| E2 | AI kiểm tra báo giá | HT | PY /quote/check + LLM | P2 | Mới | todo |
| E3 | Gửi báo giá / version mới, sửa điều khoản nháp | T | N state machine | P1 | App cũ, OCE | done (như Proposal app cũ: tên, lời giới thiệu, thời gian thi công; tab Báo giá toàn cục GET /v1/quotes) |
| E4 | Khách xem dự án | KH | N + rules | P1 | OCE | done (API) |
| E5 | Duyệt báo giá. Chỉ khách từ chối hoặc yêu cầu sửa | KH hoặc T xác nhận duyệt thay | N khoá snapshot (sha256) | P1 | App cũ, OCE | done (thợ xác nhận thay lưu ngoài snapshot, PDF ghi rõ, [ADR-0026](../04-decisions/0026-on-behalf.md)) |
| E6 | Báo giá + hợp đồng PDF (lịch thanh toán, phát sinh) | HT | N gom dữ liệu, PY /documents (reportlab) | P1 | App cũ, OCE | done (tải trên web) |
| E7 | Nhắn tin thợ ↔ khách (chữ, ảnh, ghi âm, file) | T, KH | N + Postgres + WebSocket (ADR-0015) | P2 | App cũ | wip (chữ + ảnh, realtime, đã xem) |
| F1 | Lịch thi công, tiến độ và nhật ký ngày làm, số thợ, ghi chú, ảnh theo việc | T, KH xem | N + PY /schedule/plan, /schedule/shift, /progress/overall | P1 | OCE | done ([ADR-0025](../04-decisions/0025-schedule-calendar.md)). Lịch kéo được, tuỳ chọn sau ký, việc Chờ, phát sinh tăng đã duyệt và ảnh Trước / Đang làm / Xong. Chỉ cập nhật % dòng báo giá mới tính lại tiến độ chung. [ADR-0025](../04-decisions/0025-schedule-calendar.md) |
| F2 | Nhật ký thi công (giọng nói) | T | STT + LLM | P3 | OCE | todo |
| F3 | Phát sinh theo hạng mục từ tạo tới duyệt | T → KH hoặc T xác nhận duyệt thay | PY /quote/delta + /contract/value, N trạng thái | P1 | App cũ, OCE | Giảm trừ vào đợt chưa trả, dư → thợ hoàn. Loại **nhập số tiền** vẫn Xuất → QR, không cần khách duyệt |
| G1 | Mở đợt thanh toán khi đạt mốc (ký / % tiến độ / trạng thái) | HT | N + PY /payments/schedule | P1 | OCE | done |
| G2 | Ghi nhận đã trả / đã nhận, quá hạn 7 ngày | KH, T | N | P1 | App cũ | Thợ xác nhận thay qua pay khi đợt due hoặc overdue, trừ phát sinh đã có yêu cầu G4. Khách vẫn tự báo đã trả |
| G4 | Thanh toán phát sinh nhập số tiền. Thợ và khách chọn VietQR toàn bộ hoặc một phần. Thợ ghi tiền mặt kèm ghi chú hoặc ảnh, địa điểm nhận tiền (tự lấy vị trí, bấm xem bản đồ, không bắt buộc). | T, KH, HT | N (VietQR EMVCo, webhook SePay, SSE, chat E7) + PY /payments/reconcile | P2 | Mới | wip (đối soát chung, đủ tiền → đợt tự "Đã nhận". Mỗi lần nhận có tin hệ thống và toast cho hai bên. Lịch sử và biên nhận PDF phân biệt hình thức. Chưa áp dụng cho đợt thường G1/G2. Trang test `/dev/bank-transfers`, [ADR-0011](../04-decisions/0011-vietqr-bank-transfer-webhook.md)) |
| G3 | Giữ lại bảo hành (đợt 5%, đến hạn khi đóng dự án) | HT | PY | P2 | OCE | done |
| H1 | Punch list + nhận bàn giao (→ bảo hành), đóng dự án | KH, T | N | P1 | OCE | Ảnh lỗi và ảnh đã sửa trên Cloudinary. T có thể xác nhận bàn giao thay KH sau khi đóng hết lỗi |
| H2 | Biên bản nghiệm thu PDF | KH, T | N + PY /documents/acceptance | P2 | OCE | done (chưa ký điện tử) |
| H3 | Bảo hành | KH → T | N | P2 | OCE | done (khách báo trong hạn + ảnh, thợ nhận hẹn ngày / từ chối có lý do / xử lý, khách xác nhận; chặn đóng dự án) |
| H4 | Đánh giá thợ | KH | N | P2 | Mới | done (khách chấm sao chung + 3 tiêu chí + nhận xét sau bàn giao, sửa được; thợ trả lời 1 lần; điểm trung bình trên thẻ thợ) |
| I1 | Trợ lý chat AI cho thợ | T | LLM + tool /quote/calc | P3 | App cũ, CAC2 | todo |
| J1 | Admin: nạp giá Sở XD | AD | PY catalog_import prices (PDF → bảng) + POST /admin/price-imports, GW /v1/admin/*, màn quản trị | P2 | Mới, OCE | done (xem trước rồi nạp, [ADR-0009](../04-decisions/0009-admin-by-uid-allowlist.md)) |

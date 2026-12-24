# ADR: quyết định kiến trúc

Mỗi quyết định lớn một file `NNNN-ten-ngan.md` theo [mẫu](../templates/adr.md). Không sửa ADR cũ; đổi hướng thì viết ADR mới và ghi "Thay thế ADR-NNNN".

| ADR | Quyết định | Trạng thái |
|---|---|---|
| [0001](0001-node-gateway-python-compute.md) | Node.js gateway + Python cho xử lý phức tạp | Đã chốt |
| [0002](0002-money-in-estimator-integer-vnd.md) | Tiền chỉ tính ở estimator, số nguyên đồng | Đã chốt |
| [0003](0003-contractor-creates-project-client-accepts-invite.md) | Thợ tạo dự án, khách chấp nhận lời mời | Đã chốt |
| [0004](0004-flutter-web-for-testing.md) | Flutter cho cả web (test) và mobile | Đã chốt |
| [0005](0005-monorepo-and-docs-as-source-of-truth.md) | Monorepo + docs/ là nguồn sự thật | Đã chốt |
| [0006](0006-postgres-for-business-data.md) | PostgreSQL cho dữ liệu nghiệp vụ + danh mục, Firebase chỉ Auth/FCM | Đã chốt |
| [0008](0008-map-provider.md) | Bản đồ địa chỉ dự án: flutter_map + Mapbox (OSM chỉ dev), geocoding qua gateway | Đã chốt |
| [0007](0007-cloudinary-for-photos.md) | Ảnh trên Cloudinary (authenticated, URL ký), metadata ở Postgres | Đã chốt |
| [0010](0010-llm-provider-and-prompts.md) | Trợ lý AI: service riêng, não LLM sau interface, prompt là dữ liệu có version | Đã chốt |
| [0009](0009-admin-by-uid-allowlist.md) | Quản trị = uid trong ADMIN_UIDS (hoặc đăng nhập ảo vai admin) | Đã chốt |
| [0011](0011-vietqr-bank-transfer-webhook.md) | Chuyển khoản VietQR, đối soát tự động qua webhook SePay | Đã chốt |
| [0012](0012-wall-condition-vit-classifier.md) | Đánh giá tình trạng tường: ViT-B/16 tự train chạy trong vision | Đã chốt (bản thử) |
| [0013](0013-ai-material-import-mapping.md) | Nhập vật liệu qua AI: AI trả cách ghép cột, estimator dựng bảng và kiểm nguồn giá | Đã chốt (bản thử) |
| [0014](0014-shop-search-serper.md) | Tìm cửa hàng vật tư gần nhất qua Serper (Google Maps), gateway tự tính khoảng cách | Đã chốt |
| [0015](0015-direct-chat-postgres-websocket.md) | Nhắn tin thợ ↔ khách: Postgres + WebSocket của gateway, theo cặp thợ–khách | Đã chốt |
| [0016](0016-llm-gateway-openai-compatible.md) | Não trợ lý AI mặc định qua cổng OpenAI-compatible (vibi.top, DeepSeek), bổ sung ADR-0010 | Đã chốt |
| [0017](0017-assistant-streaming-over-ws.md) | Trợ lý AI trả lời dần: NDJSON assistant → gateway → WebSocket sẵn có; khung xương cho bảng | Đã chốt |
| [0018](0018-codex-cli-provider.md) | Trợ lý trên máy dev dùng Codex CLI với tài khoản ChatGPT, tự chuyển sang DeepSeek khi lỗi (bổ sung ADR-0016) | Đã chốt |
| [0019](0019-cockpit-and-ai-bridge.md) | Cockpit làm nguồn chính, DeepSeek dự phòng tự động, bridge Codex CLI bật tay | Đã chốt |
| [0020](0020-ai-chat-kit-import-sessions-scope-guard.md) | Bộ khung chat AI dùng chung; phiên nhập nhiều file, bản gốc Cloudinary; chặn phạm vi 2 lớp cho mọi AI | Đã chốt |
| [0021](0021-tt38-city-prices-basis.md) | Định mức TT 38/2026, giá theo 3 thành phố, ghi rõ nguồn từng đơn giá | Đã chốt |
| [0022](0022-market-prices-serper-no-cache.md) | Giá thị trường qua Serper Shopping, mỗi lần tìm là giá mới, chỉ để tham khảo | Đã chốt |
| [0024](0024-room-retexture-cockpit-image.md) | Ảnh phòng thật được AI lát lại bằng Cockpit gpt-image, câu lệnh ảnh do code ghép, bộ lọc phạm vi phòng | Đã chốt |
| [0025](0025-schedule-calendar.md) | Lịch thi công thanh màu | Đã chốt |
| [0026](0026-on-behalf.md) | Thợ xác nhận thay khách | Đã chốt |

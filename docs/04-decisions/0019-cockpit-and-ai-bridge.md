# ADR-0019: Cockpit làm nguồn chính, DeepSeek dự phòng tự động, bridge Codex CLI bật tay

- Trạng thái: Đã chốt
- Ngày: 2026-12-23
- Bổ sung [ADR-0016](0016-llm-gateway-openai-compatible.md) và [ADR-0018](0018-codex-cli-provider.md)

## Bối cảnh

Gợi ý vật liệu (C5) và nhập vật liệu (C6) dùng chung provider của assistant. Hai luồng cần gọi công cụ,
nhận dữ liệu có cấu trúc và tiếp tục ngay trong lượt khi nguồn chính hết hạn mức hoặc quá giờ.

Trong [lần thử ngày 22/12/2026](../ai-handoff/plans/C5-cockpit-and-ai-bridge.md) trên máy hung, Cockpit
trả lời chat trong khoảng 2–3 giây. Gọi công cụ bắt buộc, JSON Schema strict, stream và ảnh đầu vào đều đạt.
Cockpit là phần mềm bên thứ ba có thể gộp nhiều tài khoản. Dự án cần một cách dùng Codex độc lập với Cockpit.

## Quyết định

- Trên máy hung, chọn `LLM_PROVIDER=cockpit` cho cả C5 và C6. Assistant gọi `gpt-6.3-astra` qua
  `http://localhost:63888/v1`. Cấu hình mặc định trong repo vẫn là `gateway` để máy khác chạy được.
- Khi Cockpit trả `LLMError`, assistant gửi cùng lịch sử thẳng sang `gateway:deepseek-v4.1-flash`.
  Các vòng công cụ còn lại của lượt dùng DeepSeek. Lượt mới thử lại Cockpit. Ghi provider và model
  thực sự trả lời để kiểm tra được lần chuyển dự phòng.
- Giữ [ai-bridge](../03-services/ai-bridge.md) là service nội bộ dùng chung. Khi muốn dùng Codex CLI qua
  HTTP, người vận hành mở service bằng `./scripts/dev.ps1 -Bridge` và chọn `LLM_PROVIDER=bridge`.
  Nếu bridge lỗi, assistant cũng chuyển thẳng sang DeepSeek. Provider `codex` gọi CLI trực tiếp vẫn được giữ.
- Cockpit và bridge dùng `tool_choice=required` khi assistant bắt buộc gọi công cụ. DeepSeek giữ
  `auto` và một lần nhắc theo ADR-0016.

## Các lựa chọn đã cân nhắc

| Phương án | Đánh đổi |
|---|---|
| Dùng Codex CLI trực tiếp hằng ngày | Ít tiến trình hơn khi so với bridge, nhưng giao thức app-server nằm riêng trong assistant. Cockpit đáp ứng đủ nhu cầu và trả lời nhanh trên máy hung. |
| Tự chuyển Cockpit → bridge → DeepSeek | Thêm thời gian chờ khi lỗi và có thể dùng tiếp hạn mức của cùng tài khoản. Chuyển thẳng sang DeepSeek tránh cả hai rủi ro. |
| Chỉ giữ Cockpit và DeepSeek | Ít service phải vận hành hơn nhưng thiếu API dùng chung để gọi Codex độc lập khi Cockpit gặp sự cố. |

## Hệ quả

- Khi dùng Cockpit, cần tin cậy cách phần mềm quản lý phiên, chọn tài khoản và xử lý dữ liệu hội thoại.
  Gộp tài khoản có thể khiến yêu cầu đi qua tài khoản ngoài dự kiến hoặc dùng hết hạn mức của tài khoản đó.
  Giữ khoá trong `.secrets/local.env`. Khi bật dự phòng, cổng DeepSeek cũng nhận lịch sử nếu nguồn chính lỗi.
- Bridge chỉ nghe trên localhost, cần khoá nội bộ và máy đã đăng nhập Codex. Dự án phải duy trì bộ chuyển
  giao thức và kiểm tra lại khi CLI thay đổi. Xem [cách bật từng nguồn](../setup/local-environment.md#trợ-lý-ai-c5-c6).
- Flutter vẫn chỉ gọi gateway của ứng dụng. API ảnh của bridge chưa nối vào app. Estimator tiếp tục tính
  tiền và khối lượng, người dùng xác nhận gợi ý trước khi áp dụng.

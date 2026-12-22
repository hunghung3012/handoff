# ADR-0018: Dùng Codex CLI cho trợ lý trên máy dev, dự phòng bằng DeepSeek

- Trạng thái: Đã chốt
- Ngày: 2026-12-22

> Cập nhật 23/12/2026 theo [ADR-0019](0019-cockpit-and-ai-bridge.md). Máy hung dùng Cockpit hằng ngày.
> Assistant giữ provider `codex` gọi CLI trực tiếp. Service [ai-bridge](../03-services/ai-bridge.md) là cách mới
> để các service dùng chung Codex CLI qua HTTP khi bật tay.

## Bối cảnh

Ngày 22/12, hung chọn GPT-6.3-Astra với mức suy nghĩ `low` cho cả gợi ý vật liệu (C5) và nhập vật liệu (C6)
trên máy dev của hung. Máy đã đăng nhập Codex CLI bằng tài khoản ChatGPT. Trợ lý cần trả lời dần theo
[ADR-0017](0017-assistant-streaming-over-ws.md), tra catalog qua công cụ của service và tiếp tục được
khi CLI gặp lỗi hoặc tài khoản hết hạn mức.

### Kết quả đo giao thức ở bước [0]

[Báo cáo gốc](../ai-handoff/reports/C5-codex-provider-protocol/README.md) ghi nhận các lượt thử ngày 22/12/2026
trên máy hung với `codex-cli 0.179.0`, `effort=low`, `ephemeral=true`, thư mục tạm rỗng và sandbox chỉ đọc.
Thời gian dưới đây tính cho từng lượt thử giao thức.

| Phép thử | Tổng thời gian | Mảnh đầu tiên | Số mảnh `item/agentMessage/delta` | Kết quả |
|---|---:|---:|---:|---|
| Trả lời bằng chữ | 4,7 s | 3,2 s | 53 | Nhận được chữ dần đến khi lượt hoàn tất |
| Ép JSON bằng `outputSchema` | 5,7 s | 3,6 s | 99 | JSON đúng cấu trúc, có `search_materials` và `reply`, đọc được khi đang nhận |

| Kiểm tra | Quan sát |
|---|---|
| Bắt tay và model | `initialize` với `clientInfo`, `capabilities: null`, sau đó gửi `initialized`. `model/list` có `gpt-6.3-astra`. |
| Suy nghĩ | Không thấy sự kiện `item/reasoning/*` ở mức `low`. |
| Yêu cầu chạy lệnh | Model từ chối, không thấy `commandExecution`. Schema không có cờ tắt hẳn shell. |
| Ảnh | Đọc được cả `localImage` và `image` dạng data URL. |
| Sai tên model | Nhận `error` và `turn/completed` với trạng thái `failed`, mã `modelNotFound`. |
| Lịch sử | Với `ephemeral=true`, cuộc thử không hiện trong app Codex. |

Số đo bước [6] cho lượt hỏi, gợi ý, nhập vật liệu và chuyển dự phòng trong app — **xem report**.

## Quyết định

- Trên máy dev đã chạy `codex login`, chọn `LLM_PROVIDER=codex`, `CODEX_MODEL=gpt-6.3-astra` và
  `CODEX_REASONING_EFFORT=low`. Codex dùng phiên ChatGPT của người chạy service, không cần OpenAI API key.
  File mẫu giữ `LLM_PROVIDER=gateway` để máy khác dùng được cổng mà không cần cài CLI.
- `CodexAppServerProvider` triển khai `LLMProvider` của [ADR-0010](0010-llm-provider-and-prompts.md).
  Service mở một tiến trình `codex app-server` khi cần, giao tiếp bằng JSONL qua stdin/stdout và xử lý
  tuần tự. Mỗi lượt chat mở một thread với `ephemeral=false` để hung xem được trong app Codex.
  Các vòng công cụ trong lượt dùng lại thread còn sống và chỉ gửi phần mới. Ảnh đi qua data URL.
- Đặt prompt hệ thống, mô tả công cụ và quy tắc cấm chạy lệnh, đọc file vào `developerInstructions`.
  Mỗi `turn/start` dùng `outputSchema` giới hạn tên công cụ. Model đề xuất `calls` gồm `name` và
  `args_json`. Service kiểm tra JSON, thực thi công cụ của trợ lý và gửi kết quả lại cho model.
  Khi nhận dần JSON, chỉ chuyển phần tham số mới của `reply` cho `ReplyWatcher`.
- Chạy trong thư mục tạm rỗng, `sandbox=read-only`, `networkAccess=false` trong sandbox và
  `approvalPolicy=never`. Client từ chối yêu cầu xin duyệt và gửi `turn/interrupt` khi thấy
  `commandExecution`, `fileChange`, `webSearch`, `mcpToolCall` hoặc `dynamicToolCall` bắt đầu.
  Đây là biện pháp ngắt khi phát hiện sự kiện, không bảo đảm lệnh chưa bắt đầu.
- Khi Codex trả `LLMError`, `FallbackProvider` chuyển cùng lịch sử sang `gateway:deepseek-v4.1-flash`
  và tiếp tục dùng gateway trong các vòng còn lại của lượt. Lượt chat mới thử lại Codex.
  Agent ghi model thực sự trả lời cuối cùng, kể cả khi model chỉ trả chữ.
- **Bổ sung [ADR-0016](0016-llm-gateway-openai-compatible.md)**. Từ 22/12 bỏ Haiku
  (`claude-haiku-5-5`) khỏi danh sách mặc định và vai trò dự phòng. Cổng giữ `deepseek-v4.1-flash`
  và `gpt-6-luna`. DeepSeek là mặc định của cổng và là phương án dự phòng cho Codex.

## Các lựa chọn đã cân nhắc

| Lựa chọn | Lý do không chọn |
|---|---|
| `codex exec` | Mặc định stdout chỉ trả lời cuối, nên chữ không chạy dần trong app trợ lý. [Chế độ JSONL](https://learn.chatgpt.com/docs/non-interactive-mode) có luồng sự kiện. Dự án chọn app-server vì đã đo được `item/agentMessage/delta` và app Codex trên máy hung [ẩn các cuộc tạo bằng exec](../ai-handoff/README.md). |
| Gọi API OpenAI bằng key | Phải quản lý thêm key và hạn mức API riêng. Mục tiêu trên máy dev là dùng phiên ChatGPT đã đăng nhập. |
| Công cụ động của app-server | [Schema 0.179.0](../ai-handoff/reports/C5-codex-provider-protocol/protocol-subset.json) có `DynamicToolCall` nhưng `thread/start` chưa có trường khai báo công cụ. `outputSchema` đã cho kết quả dùng được ở bước [0]. |

## Hệ quả

- Chỉ bật Codex trên máy dev đã đăng nhập. Mỗi lần gọi dùng hạn mức ChatGPT và cuộc trò chuyện có thể
  hiện trong lịch sử Codex. Khi chuyển dự phòng, gateway cũng nhận nội dung hội thoại cần cho lượt đó.
- Một tiến trình xử lý tuần tự phù hợp với máy dev một người dùng. Khi CLI chết, lần gọi tiếp theo
  mở lại tiến trình và dựng lại lịch sử. Cần kiểm tra lại giao thức khi đổi phiên bản CLI.
- Gateway dự phòng cần key và URL riêng. Có thể tắt bằng `LLM_FALLBACK_PROVIDER=none`.
  Xem [cấu hình service](../03-services/assistant.md) và [cài đặt máy dev](../setup/local-environment.md).
- Quy tắc nghiệp vụ giữ nguyên. Estimator tính tiền và khối lượng. Người dùng xác nhận gợi ý trước khi áp dụng.

# AI bridge · C5 [3]

Service nội bộ cho phép assistant gọi Codex CLI qua Chat Completions. Chỉ bật tay trên máy đã đăng nhập
Codex. Mỗi lượt chat thật dùng hạn mức của tài khoản và có thể xuất hiện trong lịch sử Codex (ADR-0018).

## Chạy trên máy dev

Trong thư mục `services/ai-bridge`, dùng Python 3.11 như assistant. Đặt `INTERNAL_KEY` trùng với assistant
qua biến môi trường hoặc file `.env` riêng của service (xem `.env.example`). Nếu khoá trống, mọi yêu cầu trả 401.

```powershell
uv run python -m ai_bridge.main
```

Bridge nghe tại `127.0.0.1:8004`. Chạy một worker, không bật reload để giữ vòng lặp hỗ trợ tiến trình con
trên Windows. Có thể đặt `CODEX_BIN` thành đường dẫn CLI. Mặc định `AI_BRIDGE_MODEL=gpt-6.3-astra`.

Mọi endpoint nhận `Authorization: Bearer <INTERNAL_KEY>` hoặc `X-Internal-Key: <INTERNAL_KEY>`.

- `GET /health` trả `status`, `running` và số yêu cầu đang chờ trong `queue`. Không chạy CLI để kiểm tra đăng nhập.
- `GET /v1/models` liệt kê model chat và `gpt-image-2`. API tạo ảnh chưa có trong bước này.
- `POST /v1/chat/completions` nhận `model`, `messages`, ảnh data URL hoặc HTTP(S), `tools`, `tool_choice`,
  `response_format` và `reasoning_effort` (mặc định `low`). Mặc định trả JSON. Bên gọi thực thi hàm
  và gửi lại lịch sử kèm kết quả. Codex áp dụng JSON Schema qua `outputSchema`. Bridge kiểm tra cú pháp JSON,
  tên hàm và kiểu object của tham số.

Đặt `stream: true` để nhận SSE. Ghép `delta.content` hoặc nối `delta.tool_calls[].function.arguments`
theo `index` cho tới khi có `finish_reason`. Nếu đặt `stream_options: {"include_usage": true}`, bridge gửi thêm
một sự kiện có `choices: []` và `usage` trước `data: [DONE]`. Lỗi trước mảnh đầu giữ nguyên mã HTTP.
Lỗi khi đang phát đi qua sự kiện `error` rồi `[DONE]`, không có `finish_reason`. Hãy bỏ phần trả lời dở khi gặp lỗi.

Mỗi yêu cầu mở thread riêng trong sandbox chỉ đọc. Bridge chỉ khởi động CLI khi có chat, tối đa
`AI_BRIDGE_CONCURRENCY` tiến trình (mặc định 1). `AI_BRIDGE_TIMEOUT_S` tính cả thời gian xếp hàng
(mặc định 120 giây). Tiến trình rảnh tự tắt sau `AI_BRIDGE_IDLE_S` (mặc định 600 giây).

## Kiểm thử

Chạy `uv run pytest` và `uv run ruff check`. Test dùng CLI Python giả giao tiếp JSONL qua pipe, không cần
đăng nhập và không tốn lượt Codex.

# AI bridge · C5 [4]

Service nội bộ cho phép assistant gọi Codex CLI qua Chat Completions và Images. Chỉ bật tay trên máy đã đăng nhập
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
- `GET /v1/models` liệt kê model chat và `gpt-image-2`.
- `POST /v1/chat/completions` nhận `model`, `messages`, ảnh data URL hoặc HTTP(S), `tools`, `tool_choice`,
  `response_format` và `reasoning_effort` (mặc định `low`). Mặc định trả JSON. Bên gọi thực thi hàm
  và gửi lại lịch sử kèm kết quả. Codex áp dụng JSON Schema qua `outputSchema`. Bridge kiểm tra cú pháp JSON,
  tên hàm và kiểu object của tham số.
- `POST /v1/images/generations` nhận JSON với `prompt`, tuỳ chọn `size` (ví dụ `1024x1024`, mặc định `auto`).
- `POST /v1/images/edits` nhận thêm một file `image` qua multipart/form-data hoặc chuỗi
  `image` dạng `data:image/png;base64,…` trong JSON. Không tải ảnh từ URL bên ngoài.

Hai endpoint ảnh dùng `model=gpt-image-2`, chỉ nhận `n=1` và trả `{"created":…,"data":[{"b64_json":"…"}]}`.
Mỗi yêu cầu dùng một lượt `$imagegen` trên model Codex đã cấu hình. Lượt ảnh dùng tiến trình riêng với
thread tạm, sandbox cho ghi trong thư mục tạm, tắt mạng trong sandbox và chặn lệnh shell như chat.
Sau khi lượt kết thúc, bridge tìm PNG mới trong `$CODEX_HOME/generated_images/<threadId>/`
(`CODEX_HOME` mặc định là `~/.codex`). Bridge ưu tiên file do `imageGeneration.savedPath` báo,
sau đó đến PNG mới nhất của lượt, cuối cùng là `out.png` trong thư mục tạm riêng.
Bridge kiểm tra chữ ký PNG và trả 502 nếu thiếu ảnh hoặc file không hợp lệ. Sau mỗi lượt, bridge
đóng tiến trình và dọn thư mục tạm, giữ nguyên ảnh trong `generated_images` của Codex.

Đặt `stream: true` để nhận SSE. Ghép `delta.content` hoặc nối `delta.tool_calls[].function.arguments`
theo `index` cho tới khi có `finish_reason`. Nếu đặt `stream_options: {"include_usage": true}`, bridge gửi thêm
một sự kiện có `choices: []` và `usage` trước `data: [DONE]`. Lỗi trước mảnh đầu giữ nguyên mã HTTP.
Lỗi khi đang phát đi qua sự kiện `error` rồi `[DONE]`, không có `finish_reason`. Hãy bỏ phần trả lời dở khi gặp lỗi.

Chat dùng sandbox chỉ đọc. Bridge khởi động CLI theo nhu cầu, dùng chung giới hạn
`AI_BRIDGE_CONCURRENCY` (mặc định 1) cho chat và ảnh. Thời gian chờ tính cả lúc xếp hàng,
`AI_BRIDGE_TIMEOUT_S` mặc định 120 giây cho chat và `AI_BRIDGE_IMAGE_TIMEOUT_S` mặc định 240 giây cho ảnh.
Tiến trình chat rảnh tự tắt sau `AI_BRIDGE_IDLE_S` (mặc định 600 giây).

## Kiểm thử

Chạy `uv run pytest` và `uv run ruff check`. Test dùng CLI Python giả giao tiếp JSONL qua pipe, không cần
đăng nhập và không tốn lượt Codex.

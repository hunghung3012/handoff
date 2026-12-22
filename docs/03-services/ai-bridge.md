# services/ai-bridge · Codex CLI qua HTTP (C5, C6)

Bridge cung cấp một phần API Chat Completions và Images kiểu OpenAI trên **`127.0.0.1:8004`**.
Chỉ bật tay trên máy dev đã đăng nhập Codex. Theo [ADR-0019](../04-decisions/0019-cockpit-and-ai-bridge.md),
khi Cockpit lỗi, [assistant](assistant.md) chuyển thẳng sang DeepSeek. Muốn dùng bridge, phải chọn
`LLM_PROVIDER=bridge` riêng trong assistant. Flutter vẫn chỉ gọi gateway của ứng dụng.

## Bật trên máy dev

1. [Cài Codex CLI và đăng nhập](../setup/local-environment.md#codex-cli-trên-máy-dev). Kiểm tra
   `codex login status` bằng tài khoản chạy service.
2. Đặt `INTERNAL_KEY` trùng với assistant qua biến môi trường hoặc `services/ai-bridge/.env`
   theo [file mẫu](../../services/ai-bridge/.env.example). Chỉ lưu khoá thật ngoài git.
3. Từ gốc repo, chạy `./scripts/dev.ps1 -Bridge`. Nếu chỉ cần bridge, vào `services/ai-bridge`
   và chạy `uv run python -m ai_bridge.main` bằng Python 3.11. Dùng một worker, tắt reload
   để vòng lặp sự kiện trên Windows hỗ trợ tiến trình con.

| Biến của bridge | Mặc định | Ý nghĩa |
|---|---|---|
| `INTERNAL_KEY` | Trống | Khi trống, mọi yêu cầu đều bị từ chối. |
| `CODEX_BIN` | `codex` | Lệnh trong PATH hoặc đường dẫn đến CLI. |
| `AI_BRIDGE_MODEL` | `gpt-6.3-astra` | Model chat, phải khớp cấu hình của assistant. |
| `AI_BRIDGE_CONCURRENCY` | `1` | Số lượt chạy đồng thời, dùng chung cho chat và ảnh. |
| `AI_BRIDGE_IDLE_S` | `600` | Số giây rảnh trước khi tắt tiến trình chat. |
| `AI_BRIDGE_TIMEOUT_S` | `120` | Giới hạn một yêu cầu chat, tính cả thời gian xếp hàng. |
| `AI_BRIDGE_IMAGE_TIMEOUT_S` | `240` | Giới hạn một yêu cầu ảnh, tính cả thời gian xếp hàng. |

## API và xác thực

Mọi endpoint, kể cả `/health`, cần một trong hai header `Authorization: Bearer <INTERNAL_KEY>`
hoặc `X-Internal-Key: <INTERNAL_KEY>`. Chỉ dùng qua localhost, không đưa cổng 8004 ra Internet.

| Endpoint | Kết quả |
|---|---|
| `GET /health` | `{"status":"ok","running":false,"queue":0}` khi chưa mở CLI. `running` cho biết có tiến trình đang chạy, `queue` chỉ đếm yêu cầu đang chờ. |
| `GET /v1/models` | Danh sách `data` gồm model chat đã cấu hình và `gpt-image-2`. |

Hai lệnh GET trên không khởi động CLI hay kiểm tra đăng nhập. Bridge chỉ mở `codex app-server` khi cần.
Chat tái sử dụng tiến trình, tạo thread cho từng yêu cầu và dùng sandbox chỉ đọc. Hội thoại có thể xuất hiện
trong lịch sử Codex. Mỗi lượt thật dùng hạn mức của tài khoản đang đăng nhập.

### Chat và gọi công cụ · `POST /v1/chat/completions`

Ví dụ body JSON cho một lượt chat với cấu hình mặc định.

```json
{
  "model": "gpt-6.3-astra",
  "messages": [{"role": "user", "content": "Cần hỏi gì trước khi chọn sơn tường?"}],
  "reasoning_effort": "low",
  "stream": false
}
```

- `messages` nhận các vai trò `system`, `user`, `assistant` và `tool`. Nội dung người dùng có thể
  gồm các phần `text` và `image_url` với URL HTTP(S) hoặc data URL ảnh base64.
- Khai báo hàm trong `tools`. `tool_choice` nhận `auto`, `required`, `none`, tên hàm hoặc object
  chỉ định hàm. Bridge dùng `outputSchema` để giới hạn lời gọi. **Bên gọi thực thi hàm** rồi gửi lại
  toàn bộ lịch sử, gồm `assistant.tool_calls` và kết quả `tool` có `tool_call_id` tương ứng.
- `response_format.type` nhận `text`, `json_object` hoặc `json_schema`. Khi chọn `json_schema`, gửi kèm
  `response_format.json_schema`. Mức `reasoning_effort` mặc định là `low`.
- Phản hồi JSON có `choices[0].message` chứa `content` hoặc `tool_calls`, cùng `choices[0].finish_reason`
  và `usage`.

Với `stream: true`, đọc từng sự kiện SSE `data: …`. Ghép `delta.content` hoặc nối các mảnh
`delta.tool_calls[].function.arguments` theo `index`. Đợi `finish_reason` trước khi dùng kết quả.
Nếu đặt `stream_options.include_usage=true`, bridge gửi thêm một sự kiện có `choices: []` và `usage`
trước `data: [DONE]`. Nếu gặp sự kiện `error` rồi `[DONE]` mà thiếu `finish_reason`, bỏ kết quả dở.

### Tạo và sửa ảnh

| Endpoint | Dữ liệu gửi |
|---|---|
| `POST /v1/images/generations` | JSON có `prompt` bắt buộc, `size` tuỳ chọn, mặc định `auto` hoặc dạng `1024x1024`. |
| `POST /v1/images/edits` | Cùng các trường trên và một file `image` qua `multipart/form-data` hoặc `image` dạng data URL trong JSON. Không nhận đường dẫn máy hoặc URL HTTP(S). |

Cả hai chỉ hỗ trợ `model=gpt-image-2`, `n=1` và `response_format=b64_json`.
Phản hồi có dạng `{"created":…,"data":[{"b64_json":"…"}]}`. Giải mã base64 để lấy PNG.
Một lượt ảnh ước tính tốn hạn mức gấp **3–5 lần** một lượt chat. App chưa gọi hai endpoint này.

Mỗi yêu cầu ảnh dùng `$imagegen` trong tiến trình và thread tạm riêng, cho phép ghi trong thư mục tạm.
Sau `turn/completed`, bridge tìm kết quả theo thứ tự sau.

1. Ưu tiên PNG mới do sự kiện `imageGeneration.savedPath` báo trong đúng thư mục
   `$CODEX_HOME/generated_images/<threadId>/`. Nếu chưa đặt `CODEX_HOME`, dùng `~/.codex`.
2. Nếu thiếu đường dẫn phù hợp, chọn PNG mới nhất tạo từ lúc bắt đầu lượt trong chính thư mục thread đó.
3. Nếu vẫn không có, thử `out.png` trong thư mục tạm riêng của lượt.

Bridge từ chối liên kết, kiểm tra chữ ký PNG trước khi trả ảnh, đóng tiến trình và dọn thư mục tạm.
Ảnh gốc trong `generated_images` của Codex vẫn còn.

### Lỗi

Trước khi phát SSE, lỗi HTTP có dạng `{"error":{"message":"…","type":"…","code":"…"}}`.

| HTTP | Nguyên nhân |
|---|---|
| 400 | Body, tên model hoặc lựa chọn công cụ không hợp lệ. |
| 401 | Thiếu hoặc sai khoá nội bộ, hoặc service chưa đặt khoá. |
| 429 | Hết hạn mức hoặc bị giới hạn tần suất. Có `Retry-After` nếu biết thời gian chờ. |
| 502 | Lượt Codex thất bại, kết quả sai định dạng, thiếu ảnh hoặc PNG không hợp lệ. |
| 503 | CLI không khả dụng hoặc chưa đăng nhập. |
| 504 | Hết thời gian chờ. |

## Kiểm thử

Trong `services/ai-bridge`, chạy `uv run pytest` và `uv run ruff check`. Test dùng Codex giả qua JSONL,
kể cả khi assistant gọi bridge qua HTTP trên localhost.

**Kết quả hung chạy với Codex thật ngày 23/12/2026**, sau khi sửa cách đọc PNG theo thread.

| Phép thử qua bridge | Thời gian | Kết quả |
|---|---:|---|
| Chat | 4,9 s | Đạt |
| Gọi công cụ với `tool_choice=required` | 4,5 s | Đạt |
| Tạo ảnh qua `/v1/images/generations` | 35 s | Đạt |

Đây là thời gian của từng lượt thử trên máy hung. Lần chạy thật này chưa đo sửa ảnh hoặc stream.

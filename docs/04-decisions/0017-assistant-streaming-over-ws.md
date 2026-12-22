# ADR-0017: Trợ lý AI trả lời dần: NDJSON assistant → gateway, đẩy xuống app qua WebSocket sẵn có

- Trạng thái: Đã chốt (2026-12-20, hung chốt mục tiêu; kế hoạch `docs/ai-handoff/plans/C5-assistant-streaming.md`)
- Ngày: 2026-12-20

## Bối cảnh
1 lượt trợ lý vật liệu (C5) và nhập vật liệu qua AI (C6) mất 20–140 giây (nhiều vòng tra catalog + model suy nghĩ).
Trước đây app chỉ hiện 3 chấm "đang gõ" rồi hiện cả câu trả lời. hung chốt (20/12/2026): trong lúc chờ phải thấy
AI đang làm gì (các bước tra catalog, dòng suy nghĩ, lời nhắn chạy dần); phần mang tính tổng thể (bảng vật liệu, câu
hỏi lựa chọn, bảng nhập vật liệu) không chạy dần mà hiện khung xương mờ có shimmer đúng hình rồi chuyển mượt sang thật.

Đo thật qua cổng vibi.top (`stream: true`, AI kiến trúc 20/12/2026):

| Model | Chữ (`content`) | Tham số công cụ (`tool_calls[].function.arguments`) | Suy nghĩ (`reasoning_content`) |
|---|---|---|---|
| `deepseek-v4.1-flash` | chạy dần | **về 1 cục ở cuối** (cổng gom lại) | có, chạy dần |
| `claude-haiku-5-5` | chạy dần | **chạy dần** | không |

Câu trả lời cuối đi qua tham số công cụ `reply` (ADR-0010), nên lời nhắn chỉ chạy dần được với model cho tham số
chạy dần; code không được giả định model nào.

## Quyết định
1. **assistant**: `LLMProvider.generate_stream(..., on_event)` (mặc định gọi `generate()` không phát gì → Gemini / giả
   vẫn chạy). `OpenAICompatProvider` đọc SSE, ráp lại phản hồi rồi đi cùng đường kiểm JSON như bản không stream.
   Lỗi trước byte đầu thử lại như cũ; đứt giữa chừng không thử lại (đã phát sự kiện).
2. Tham số `reply` dở dang đọc bằng `pydantic_core.from_json(..., allow_partial="trailing-strings")` (`ReplyWatcher`):
   phát phần đuôi mới của `message`, báo khối sắp có (`items` / `stage=review` → `materials`, `questions` → `inquiry`,
   nhập vật liệu: `mappings` → `import_table`). Sau 1 vòng tra catalog agent báo sớm `pending: materials` (DeepSeek không
   cho thấy tham số dở dang).
3. Endpoint mới `POST /chat/stream`, `POST /material-import/chat/stream` trả **NDJSON** (1 dòng JSON / sự kiện:
   `status`, `thinking`, `text`, `pending`, `blocked`, dòng cuối `final` | `error`). Endpoint JSON cũ giữ nguyên.
   C6 [2b] bổ sung `blocked` ngay trước `final` khi lượt đã phát tiến trình bị chặn để app bỏ phần tạm của lượt đó.
4. **gateway** gọi endpoint stream, đẩy từng sự kiện xuống socket của thợ qua `ChatHub` của ADR-0015
   (`assistant.progress {scope, conversationId|importId, turnId, seq, event}`, hết lượt `assistant.done`), gom `text` /
   `thinking` 100 ms. **POST HTTP vẫn trả kết quả đầy đủ y như cũ**, dữ liệu lưu không phụ thuộc WebSocket.
5. **app**: `AssistantTurnController` nghe `ChatRealtime` dùng chung; widget `common/widgets/ai/` (bước, khung suy nghĩ,
   chữ chạy + con trỏ, khung xương bảng / lựa chọn, chuyển cảnh). Chưa có sự kiện / mất WS → 3 chấm như cũ.

## Các lựa chọn đã cân nhắc
- **SSE qua HTTP từ gateway tới app**: Flutter web + dio không đọc body dần ổn định, và app đã có WebSocket (ADR-0015).
  Thêm SSE là thêm 1 đường realtime thứ 2 phải xác thực, nối lại riêng.
- **POST trả luồng thay cho JSON**: đổi hợp đồng API, app cũ / test vỡ; mất WS là mất cả kết quả. Giữ POST, WS chỉ là
  phần "xem trước" nên an toàn hơn.
- **Cho bảng vật liệu chạy dần từng dòng**: dòng chưa kiểm (mã catalog, khu vực) có thể bị loại ở bước kiểm cuối →
  dòng hiện rồi biến mất. Khung xương rồi thay bằng bảng đã kiểm thì không nói sai.
- Tự viết parser JSON dở dang: `pydantic_core` có sẵn (không thêm thư viện), cùng ý `partial-json` của Vercel AI SDK.

## Hệ quả
- Thêm 2 endpoint NDJSON ở assistant, 2 loại sự kiện ở `ChatHub`; hub vẫn RAM 1 instance như ADR-0015.
- DeepSeek: thấy bước + suy nghĩ chạy dần, lời nhắn hiện 1 lần cuối; Haiku: lời nhắn chạy từng chữ.
- Khách của dự án không nhận sự kiện trợ lý (chỉ uid thợ).
- Chưa có: huỷ lượt đang chạy, nhiều instance gateway, stream ảnh minh hoạ.

# Kế hoạch: Trợ lý AI trả lời dần (streaming) + khung chờ cho bảng

- Mã nghiệp vụ: C5 (chat gợi ý vật liệu), C6 (nhập vật liệu qua AI, bước [8]) · Nhánh: `feat/C5-assistant-streaming`
- Người review: AI kiến trúc (thread dự án) · Làm theo [`../PROTOCOL.md`](../PROTOCOL.md). Làm **sau** `C5-deepseek-provider` (đã merge, `ad5cc8b`).

## 1. Mục tiêu (người dùng thấy gì)
hung chốt 20/12: thợ không phải nhìn 3 chấm "đang gõ" suốt 20–140 giây. Trong lúc AI làm, ô trả lời hiện dần:
1. **Các bước đang làm**: "Đang đọc yêu cầu…", "Đang tra Gạch lát nền…" ✓, "Đang tra Vữa…" ✓ (dòng mới nối dần, xong thì tích).
2. **"Đang suy nghĩ…"**: khung mờ, thu gọn, chạy chữ suy nghĩ của model (model nào có). Xong đổi thành "Đã suy nghĩ 23 giây", bấm mở xem lại được.
3. **Lời nhắn chạy dần từng chữ** (model nào cho chạy dần, xem mục 3), có con trỏ nhấp nháy.
4. **Phần mang tính tổng thể (bảng vật liệu, câu hỏi lựa chọn, bảng nhập vật liệu) không chạy dần**: chờ sinh xong mới hiện,
   trong lúc chờ hiện **khung xương mờ có ánh sáng chạy qua (shimmer)** đúng hình cái bảng sắp ra, kèm chữ "Đang lập danh
   sách vật liệu…". Xong thì khung mờ chuyển mượt (fade 250 ms) sang bảng thật, không nhảy bố cục.
Mất WebSocket / model không hỗ trợ: vẫn chạy như hiện nay (3 chấm rồi hiện cả câu trả lời). Không đổi dữ liệu lưu.

## 2. Phạm vi
Được sửa / thêm:
- `services/assistant/`: `llm/base.py`, `llm/openai_compat.py`, `llm/partial_json.py` (mới), `stream.py` (mới), `agent.py`,
  `import_agent.py` (chỉ bước [8]), `main.py` (endpoint mới), test.
- `services/gateway/`: `clients/python.ts` (hàm stream mới), `realtime/chat-hub.ts` (thêm loại sự kiện),
  `modules/assistant/assistant.service.ts`, `modules/material-imports/material-imports.service.ts` (bước [8]), test.
- `apps/mobile/`: `lib/src/common/widgets/ai/` (mới, widget dùng chung), `features/assistant/…`, `features/catalog/presentation/import/ai_import_screen.dart` (bước [8]), test.
- Docs ở mục 6.
Không được sửa: prompt (`prompts/`), schema DB / migration, API HTTP hiện có (giữ nguyên request/response), `.env` / `.secrets`.
Không thêm thư viện (Python dùng `pydantic_core` có sẵn; Flutter dùng `shimmer`/`Shimmer` đang có).

## 3. Hiện trạng code + số đo
| Chỗ | Đang làm gì |
|---|---|
| `assistant/agent.py` `MaterialAdvisor.chat` | Vòng: `llm.generate(...)` → nếu gọi công cụ tra catalog thì chạy rồi lặp, gặp `reply` thì `_finish`. Trả 1 lần. |
| `assistant/llm/openai_compat.py` | `stream: False`, `tool_choice=auto`, nhắc 1 lần nếu trả chữ. |
| `assistant/main.py` | `POST /chat`, `POST /material-import/chat` trả JSON 1 lần. |
| `gateway/clients/python.ts` | `assistantChat` / `assistantMaterialImport`: `fetch` chờ JSON, timeout 5 phút. |
| `gateway/modules/assistant/assistant.service.ts` `send()` | Lưu tin thợ → gọi assistant → lưu tin AI → trả cả hội thoại. |
| `gateway/realtime/chat-hub.ts` + `modules/chats/chats.ws.ts` | WebSocket sẵn có (ADR-0015): `chatHub.publish(uids, event)`, app nối qua vé `/v1/chats/ws-ticket`. |
| `apps/mobile/.../direct_chat/data/chat_socket.dart` | `ChatRealtime` (interface) + `ChatSocket`: stream `events` JSON, tự nối lại; chạy web + điện thoại. |
| `apps/mobile/.../assistant/presentation/assistant_chat_screen.dart` | `_send` → `_repo.send` (chờ), lúc chờ hiện `ChatShimmerTyping`. |
| `common/state/skeleton.dart` (`Shimmer`), `common/widgets/shimmer_box.dart` | Hiệu ứng shimmer + khối xám dùng chung. |

**Đo thật qua cổng vibi.top (AI kiến trúc, 20/12/2026, `stream: true`)** — quyết định thiết kế dựa vào bảng này:
| Model | Chữ thường (`content`) | Tham số công cụ (`tool_calls[].function.arguments`) | Suy nghĩ (`reasoning_content`) |
|---|---|---|---|
| `deepseek-v4.1-flash` | chạy dần (134 mẩu / 11 s) | **về 1 cục ở cuối** (cổng gom lại) | có, chạy dần (dù `reasoning_effort=none`) |
| `claude-haiku-5-5` | chạy dần | **chạy dần** (195 mẩu / 12 s) | không |
⇒ Lời nhắn nằm trong tham số công cụ `reply`, nên: Haiku chạy dần từng chữ; DeepSeek không chạy được lời nhắn nhưng **có
dòng suy nghĩ chạy dần + các bước tra catalog** để thợ thấy AI đang làm. Code phải chạy đúng cho cả 2 kiểu (không giả định).

Tham khảo cách làm (hung muốn học từ dự án mở): giao thức sự kiện kiểu **Vercel AI SDK UI stream** (`text-delta`,
`reasoning-delta`, `tool-input-delta`, phần dữ liệu riêng) → mình dùng tên tương tự ở mục [3]; đọc JSON dở dang bằng
**`pydantic_core.from_json(..., allow_partial="trailing-strings")`** (cùng ý `partial-json` của AI SDK); khung xương mờ
+ fade như **skeleton loader** của Material 3 / Google `flutter_ai_toolkit` (`LlmChatView` hiện chữ chạy + chỉ báo đang nghĩ).

## 4. Các bước (mỗi bước 1 commit)

### [1] Provider: sinh có luồng sự kiện (`stream`)
`llm/base.py`:
```python
@dataclass
class StreamEvent:          # C5 [1]
    kind: Literal["text", "thinking", "tool_args"]
    delta: str
    tool_index: int = 0     # chỉ cho tool_args
    tool_name: str | None = None

class LLMProvider(ABC):
    def generate_stream(self, system, messages, tools, *, require_tool=True,
                        on_event: Callable[[StreamEvent], None]) -> Completion:
        """Mặc định: gọi generate() rồi không phát gì (Gemini / Fake vẫn chạy)."""
        return self.generate(system, messages, tools, require_tool=require_tool)
```
`OpenAICompatProvider.generate_stream`: body như `_body` nhưng `"stream": True` (+ `"stream_options": {"include_usage": true}`),
`self._client.stream("POST", …)`, đọc từng dòng `data: …` tới `[DONE]`:
- `delta.content` → nối vào text, phát `StreamEvent("text", …)`;
- `delta.reasoning_content` → nối, phát `"thinking"`;
- `delta.tool_calls[i]` → gom theo `index` (`id`, `function.name` lần đầu, `arguments` nối dần), phát `"tool_args"` kèm `tool_index`, `tool_name`;
- chunk cuối có `usage` → lưu.
Ráp lại `raw` = `{"role":"assistant","content":…,"tool_calls":[…],"reasoning_content":…}` (bỏ khoá rỗng) rồi đi
**cùng đường `_parse`** (dựng dict giống phản hồi không stream) để kiểm JSON tham số y như cũ. Nhắc 1 lần khi không gọi
công cụ: giữ logic `generate` (lần nhắc cũng stream). Lỗi HTTP trước khi có byte đầu → thử lại như `_post`; lỗi giữa chừng
(đứt kết nối) → `LLMError(retryable=True)`, **không thử lại** (đã phát sự kiện cho người dùng). Hàm `generate` giữ nguyên.
Test (`tests/test_openai_compat_stream.py`, `httpx.MockTransport` trả SSE soạn sẵn): chữ chạy dần, tham số công cụ chia
nhiều mảnh theo index, tham số về 1 cục (kiểu DeepSeek), `reasoning_content`, đứt giữa chừng, `usage`, kết quả `Completion`
giống hệt bản không stream với cùng dữ liệu.

### [2] Đọc JSON dở dang → lời nhắn chạy dần + báo khối sắp có
`llm/partial_json.py` (C5 [2]): `class ReplyWatcher` nhận các mảnh `tool_args` của công cụ `reply`, sau mỗi mảnh gọi
`pydantic_core.from_json(buf, allow_partial="trailing-strings")` (bắt lỗi → chờ mảnh sau), rồi:
- `message` dài thêm so với lần trước → trả phần chữ mới (`text` delta);
- lần đầu thấy khoá `items` (hoặc `stage == "review"`) → báo `pending: materials`; thấy `questions` → `pending: inquiry`;
- không bao giờ phát lại chữ đã phát (chỉ phần đuôi mới).
Test: JSON cắt ở mọi vị trí (lặp từng ký tự của 1 reply mẫu) → ghép các delta ra đúng `message` cuối; `items` đứng trước
`message` vẫn đúng; chuỗi có `\"`, `\n`, tiếng Việt có dấu, emoji.

### [3] Agent phát sự kiện tiến trình + endpoint stream
`assistant/stream.py` (C5 [3]): kiểu sự kiện gửi gateway (JSON 1 dòng / sự kiện, NDJSON):
```
{"type":"status","key":"search:tile_floor","text":"Đang tra Gạch lát nền","state":"running"|"done","detail":"12 mẫu"}
{"type":"thinking","delta":"…"}
{"type":"text","delta":"…"}
{"type":"pending","block":"materials"|"inquiry"|"import_table","text":"Đang lập danh sách vật liệu…"}
{"type":"final","response":{…ChatResponse / ImportChatResponse…}}
{"type":"error","message":"…","status":503}
```
`agent.py`: `chat(req, emit: Callable[[dict], None] | None = None)`; `emit=None` → hành vi cũ y hệt (endpoint `/chat` không đổi).
- Đầu lượt: `status` "Đang đọc yêu cầu" (+ "Đang xem ảnh" nếu có ảnh).
- Mỗi lời gọi công cụ: `status running` trước khi chạy, `done` sau (detail: số mẫu tìm thấy). Nhãn tiếng Việt lấy từ tên
  nhóm vật liệu trong bối cảnh (`works`/catalog), không ghi cứng; tool lạ → "Đang tra catalog".
- Gọi model bằng `generate_stream`; `thinking` → chuyển thẳng (gom tối đa 1 lần / 150 ms để bớt sự kiện);
  `tool_args` của `reply` → qua `ReplyWatcher` → `text` / `pending`; `text` thường của model → `text`.
- Vòng sau 1 lượt tra catalog (đã có `search_materials` chạy) → phát sớm `pending: materials` (DeepSeek không cho thấy
  tham số dở dang nên phải báo trước; nếu cuối cùng không có danh sách thì app tự bỏ khung).
- Kết thúc: `final` với đúng `ChatResponse` như `/chat`. Lỗi → `error` (cùng nội dung `detail` như `/chat`) rồi đóng.
`main.py`: `POST /chat/stream` → `StreamingResponse(media_type="application/x-ndjson")`, chạy agent trong thread
(`anyio.to_thread` / `run_in_threadpool`) và đẩy sự kiện qua hàng đợi; header `X-Accel-Buffering: no`.
Test: FakeProvider + catalog giả → thứ tự sự kiện (status… → pending → final), `final` bằng kết quả `/chat` cùng đầu vào,
lỗi LLM → 1 sự kiện `error`. `/chat` cũ vẫn xanh.

### [4] Gateway: đọc NDJSON, đẩy xuống app qua WebSocket có sẵn
- `clients/python.ts`: `assistantChatStream(body, onEvent): Promise<unknown /* response cuối */>` đọc `res.body` theo dòng
  (`TextDecoderStream` + tách `\n`), gọi `onEvent` từng sự kiện, trả `response` của `final`; `error` → ném `AppError`
  như `call()` hiện nay; timeout giữ 5 phút. Interface `PythonServices` thêm hàm này (bản giả trong test cũng thêm).
- `realtime/chat-hub.ts`: thêm loại `{ type: 'assistant.progress'; conversationId; turnId; seq; event }` (`event` = sự kiện ở
  [3] trừ `final`) và `{ type: 'assistant.done'; conversationId; turnId }`. Comment rõ: hub dùng chung cho mọi sự kiện realtime.
- `assistant.service.ts` `send()`: tạo `turnId` (uuid), gọi `assistantChatStream`, mỗi sự kiện → `chatHub.publish([p.contractorId], …)`
  (`seq` tăng dần). **Gom `text`/`thinking` 100 ms** trước khi đẩy (bớt tin WS). Xong lưu + trả hội thoại **y như cũ**,
  rồi `assistant.done`. Lỗi → như cũ (AppError), vẫn đẩy `assistant.done`.
  Response POST thêm `turnId`? **Không** (giữ API). App nhận diện lượt bằng `conversationId` + sự kiện đầu tiên sau khi bấm gửi.
- Test (vitest): python giả phát vài sự kiện → hub nhận đúng thứ tự, đúng uid; khách không nhận; lỗi giữa chừng → `assistant.done` vẫn phát; dữ liệu lưu giống hệt luồng cũ.

### [5] Flutter: widget dùng chung `common/widgets/ai/` (thiết kế giao diện)
Đồng bộ với bubble chat hiện tại (`common/widgets/chat/`), màu lấy từ `Theme` (không mã màu cứng), chữ dùng `AppText`.
1. **`AiProgressSteps`** — danh sách bước: mỗi dòng cao 22, icon 14 (đang chạy: vòng xoay `CircularProgressIndicator(strokeWidth: 1.6)`;
   xong: `Icons.check_circle` màu `primary`), chữ 13 màu `onSurfaceVariant`, `detail` mờ hơn bên phải ("12 mẫu"). Dòng mới
   trượt vào (`AnimatedSize` + fade 200 ms). Hiện tối đa 4 dòng gần nhất, có "+N bước" nếu nhiều hơn.
2. **`AiThinkingPanel`** — khung bo 12, nền `surfaceContainerLow`, viền mảnh. Đầu: icon ✦ (`Icons.auto_awesome`, 14) + "Đang suy
   nghĩ…" (chữ có shimmer nhẹ khi đang chạy) + mũi tên. Thu gọn (mặc định): 2 dòng cuối, chữ nghiêng 12, mờ 60%, mép trên mờ dần
   (`ShaderMask`). Mở: cuộn tối đa 160 px, tự cuộn xuống cuối khi có chữ mới. Xong: "Đã suy nghĩ 23 giây", tự thu gọn.
   Không có `thinking` thì không hiện.
3. **`AiStreamingText`** — chữ của bubble AI hiện tại, cuối có con trỏ `▍` nhấp nháy 500 ms khi còn chạy; hỗ trợ đoạn **in đậm** như bubble cũ.
4. **`AiSkeletonTable`** (dùng chung cho mọi "bảng") — dùng `Shimmer` + `ShimmerBox`: thẻ cùng bo góc / padding với
   thẻ danh sách vật liệu thật; dòng tiêu đề: icon nhỏ + chữ thật (không shimmer) "Đang lập danh sách vật liệu…" kèm `…` động;
   dưới là `rows` dòng (mặc định 4), mỗi dòng 3 khối xám: cột 1 rộng 28% (khu vực), cột 2 rộng 46% (tên vật liệu, cao 12)
   + dòng phụ 30% (cao 8), cột 3 rộng 18% canh phải (giá). Tham số `columns` (danh sách tỉ lệ) để bảng nhập vật liệu dùng lại.
   Chiều cao ≈ bảng thật để khi thay không nhảy. Có `Semantics(label: "Đang lập danh sách vật liệu")`.
5. **`AiSkeletonChoices`** — 2–3 viên thuốc xám (cao 32, rộng 30–40%) cho khối câu hỏi lựa chọn.
6. **`AiPendingSwitcher`** — `AnimatedSwitcher` 250 ms (fade + size) từ khung xương sang widget thật.
Test widget (golden không bắt buộc): mỗi widget dựng được ở 360 px và 1400 px, thinking thu/mở, skeleton có đủ dòng/cột.

### [6] Flutter: màn chat trợ lý dùng luồng sự kiện
- `features/assistant/presentation/assistant_turn_controller.dart` (mới, `Cubit` hoặc `ChangeNotifier` như màn khác đang dùng):
  nghe `ChatRealtime.events` lọc `type` bắt đầu `assistant.` + đúng `conversationId`; giữ trạng thái lượt đang chạy:
  `steps`, `thinking` (+ giờ bắt đầu), `text`, `pending` (set), `done`. Bỏ sự kiện `seq` cũ / trùng. Hết lượt (POST trả về
  hoặc `assistant.done`) → xoá trạng thái, hiện hội thoại thật từ response.
- `assistant_chat_screen.dart`: lúc `_send` đang chờ, chỗ `ChatShimmerTyping` thay bằng 1 bubble AI tạm: `AiProgressSteps` →
  `AiThinkingPanel` → `AiStreamingText` → `AiSkeletonTable` (nếu `pending` có `materials`) / `AiSkeletonChoices` (nếu `inquiry`).
  Chưa có sự kiện nào trong 1,5 s đầu (hoặc WS không nối) → vẫn `ChatShimmerTyping` như cũ. Response về → bubble thật thay
  bubble tạm qua `AiPendingSwitcher` (bảng thật thay khung xương, không nhảy).
- Ô nhập vẫn khoá như hiện nay khi đang chờ. Cuộn tự xuống cuối khi bubble tạm cao lên (chỉ khi người dùng đang ở cuối).
- WebSocket: dùng `ChatRealtime` đang có trong DI (không mở socket thứ 2); nếu chưa `start()` thì gọi `start()`.
Test: controller nhận chuỗi sự kiện giả → state đúng; màn hình hiện skeleton khi `pending: materials`, thay bằng bảng thật khi response về; không có WS → 3 chấm cũ.

### [7] Docs + ADR
ADR mới `docs/04-decisions/0017-assistant-streaming-over-ws.md` (theo `docs/templates/adr.md`): stream NDJSON assistant →
gateway, đẩy xuống app qua WebSocket sẵn có (ADR-0015) thay vì SSE HTTP (Flutter web + dio không đọc body dần ổn định,
mà app đã có WS); POST vẫn trả kết quả đầy đủ (dữ liệu lưu không phụ thuộc WS); bảng đo mục 3 (DeepSeek gom tham số công cụ);
khung xương cho khối tổng thể. Thêm dòng vào bảng `docs/04-decisions/README.md`.
`docs/03-services/assistant.md` (endpoint `/chat/stream`, kiểu sự kiện), `docs/03-services/gateway.md` (sự kiện WS
`assistant.progress` / `assistant.done`), `docs/03-services/mobile.md` (widget `common/widgets/ai/`), `lib/src/common/README.md` (liệt kê widget mới).

### [8] Nhập vật liệu qua AI dùng lại cùng hạ tầng (C6)
- `import_agent.py`: `chat(req, emit=None)` phát `status` (đọc file, ghép cột, kiểm giá), `thinking`, và **`pending: import_table`**
  ngay khi model bắt đầu lượt trả lời có ghép cột (bảng xem trước không chạy dần). `main.py`: `POST /material-import/chat/stream`.
- Gateway `material-imports.service.ts`: như [4] (sự kiện có `importId` thay `conversationId`; type `assistant.progress` thêm trường `scope: "chat" | "import"`).
- Flutter `ai_import_screen.dart`: lúc chờ hiện `AiProgressSteps` + `AiThinkingPanel` + `AiSkeletonTable(columns: [...các cột bảng nhập...], text: "Đang dựng bảng vật liệu…")`.
Test như [3], [4], [6] cho luồng nhập.

## 5. Test bắt buộc
Test ở từng bước. Sửa 3 phần (assistant + gateway + mobile) → **`scripts/test-all.ps1` xanh 1 lần cuối** + `flutter analyze` sạch
(PROTOCOL mục 4). Chạy thật (không commit gì bí mật): `./scripts/dev.ps1`, mở chat trợ lý 1 dự án có khu vực, gửi yêu cầu mẫu
"Phân khúc trung bình. Phòng khách lát gạch vân đá sáng 60x60. WC lát sàn chống trơn, ốp tường gạch trắng." với
`LLM_MODEL=deepseek-v4.1-flash` rồi `claude-haiku-5-5`; chụp màn hình lúc đang chạy (bước + suy nghĩ + khung xương) và lúc xong
ở 400 px và 1400 px → `docs/ai-handoff/reports/C5-assistant-streaming-images/`.

## 6. Docs
Như bước [7].

## 7. Tiêu chí xong
- [ ] Trong lúc chờ: thấy các bước tra catalog nối dần; DeepSeek có khung "Đang suy nghĩ…" chạy chữ; Haiku có lời nhắn chạy từng chữ.
- [ ] Bảng vật liệu / câu hỏi lựa chọn / bảng nhập: hiện khung xương mờ shimmer đúng hình, thay bằng bảng thật mượt, không nhảy bố cục.
- [ ] Mất WS hoặc provider không stream (Gemini, fake): chạy như cũ, không lỗi.
- [ ] API HTTP cũ (`/chat`, `/material-import/chat`, POST gateway) giữ nguyên hợp đồng; dữ liệu lưu không đổi.
- [ ] Khách của dự án không nhận sự kiện trợ lý.
- [ ] test-all xanh, analyze sạch, có ảnh chụp 2 cỡ màn hình × 2 model trong report.

## 8. Ngoài phạm vi
Rút ngắn số vòng tra catalog / đổi prompt (việc riêng); huỷ lượt đang chạy; stream cho ảnh minh hoạ; nhiều instance gateway (hub RAM như ADR-0015).

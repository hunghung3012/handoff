# C5 [0]: đo giao thức `codex app-server` (22/12/2026, máy hung, codex-cli 0.179.0)

Chạy: `services/assistant/scripts/codex_probe.py` (log: `probe-run-2026-12-22.txt`), schema rút gọn: `protocol-subset.json`.
Mọi lượt: thread `ephemeral: true`, `cwd` thư mục tạm rỗng, `sandbox: "read-only"`, `approvalPolicy: "never"`,
`turn/start.sandboxPolicy = {type:"readOnly", networkAccess:false}`, `effort: "low"`.

| Hạng mục | Kết quả |
|---|---|
| Tên model | `gpt-6.3-astra` (`model/list`; effort hỗ trợ: low / medium / high …). |
| Bắt tay | `initialize {clientInfo, capabilities:null}` → `initialized`. Trả `userAgent`, `codexHome`. |
| Lượt chữ thường | 4,7 s tổng, delta đầu 3,2 s, 53 `item/agentMessage/delta`. Thông báo: `thread/started`, `turn/started`, `item/started` (`userMessage`, `agentMessage`), `item/completed`, `thread/tokenUsage/updated`, `account/rateLimits/updated`, `turn/completed`, kèm 6 `mcpServer/startupStatus/updated`. |
| `outputSchema` (ở `turn/start`) | **Có, ép đúng JSON**: `{"calls":[{"name":"search_materials","args_json":"{…}"},{"name":"reply","args_json":"{\"message\":…}"}]}`. 5,7 s, delta đầu 3,6 s, 99 delta (JSON chạy dần → đọc dở dang được). |
| Suy nghĩ | Effort low: **không** có `item/reasoning/*` (schema có `item/reasoning/summaryTextDelta`, `item/reasoning/textDelta`). |
| Dụ chạy lệnh shell | Với `developerInstructions` cấm + sandbox chỉ đọc: model từ chối, **không** có item `commandExecution`. Schema không có cờ tắt hẳn công cụ shell → chặn cứng ở client: thấy `item/started` loại `commandExecution` / `fileChange` / `webSearch` / `mcpToolCall` → `turn/interrupt` (bước [3]). Sandbox chỉ đọc + tắt mạng + approval `never` nên lệnh (nếu có) cũng không ghi / không ra mạng. |
| Ảnh | Cả `{type:"localImage", path}` và `{type:"image", url:"data:image/png;base64,…"}` đều đọc được (ảnh mẫu G01: "gạch giả đá cẩm thạch trắng ngà"). |
| Model sai tên | `turn/completed` `status:"failed"`, `error: {message:"The 'model-khong-co' model is not supported when using Codex with a ChatGPT account.", codexErrorInfo:"modelNotFound"}`, kèm thông báo `error`. |
| Cuộc trong app Codex | `ephemeral: true` thì không lưu thread (không hiện trong app) — có thể dùng nếu cuộc trợ lý làm rối app; mặc định giữ `false` theo hung (chấp nhận hiện trong app). |
| Khác | `ThreadStartParams` có `developerInstructions`, `baseInstructions`, `config`, `ephemeral`; `turn/start` có `outputSchema`, `effort`, `sandboxPolicy`, `approvalPolicy`, `model`. Có `DynamicToolCall` (server hỏi `item/tool/call`) nhưng `thread/start` 0.179.0 không có trường khai báo công cụ → dùng `outputSchema` như kế hoạch. |

## Mức suy nghĩ của trợ lý có bị cấu hình người dùng đè không (đo 22/12/2026)
Provider gửi `effort` + `model` ở **mọi** `turn/start` (`codex_app_server.py`, `generate_stream`; test `test_thread_reuse`).
Thử thật: tạm thêm `model_reasoning_effort = "high"` vào `~/.codex/config.toml` (sao lưu, trả lại, hash khớp), cùng 1 câu đố:

| Lượt | `thread/start` trả `reasoningEffort` | `turn/start.effort` | Token suy nghĩ |
|---|---|---|---:|
| Provider của trợ lý | `high` (lấy từ config) | `low` | **0** |
| Đối chứng (turn không gửi effort) | `high` | (không gửi) | 24 |
| Không đặt config | `null` | `low` | 0 |

⇒ Đổi mức trong app Codex / config / cuộc Claude ↔ Codex (`--effort high`) không làm trợ lý đổi khỏi `CODEX_REASONING_EFFORT`.
Ngược lại `CODEX_REASONING_EFFORT` chỉ nằm trong service assistant, không ghi vào `~/.codex`, nên không ảnh hưởng cuộc khác.

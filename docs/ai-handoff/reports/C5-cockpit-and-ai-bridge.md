# Báo cáo: trợ lý gọi Cockpit (chính) → DeepSeek (dự phòng), và bridge Codex CLI kiểu OpenAI (bật tay)

Nhánh: `feature/C5-cockpit-ai-bridge` (chưa merge, Codex không push) · Base: `cce1a39`
· [Kế hoạch](../plans/C5-cockpit-and-ai-bridge.md) tại `8dfc335`

## Commit theo bước

- [1] `140490a` `feat(C5): [1] assistant: provider Cockpit / bridge kiểu OpenAI (tool_choice required), lỗi chuyển thẳng DeepSeek`
- [2] `2eb9406` `feat(C5): [2] ai-bridge: service kiểu OpenAI trên Codex app-server (chat, tools, JSON schema, ảnh đầu vào, lỗi chuẩn, khoá nội bộ, chỉ localhost)`
- [3] `e682b6e` `feat(C5): [3] ai-bridge: stream SSE chuẩn OpenAI (chữ + tool_calls theo mảnh)`
- [4] `e40e83f` `feat(C5): [4] ai-bridge: tạo / sửa ảnh qua $imagegen trong thư mục tạm, kiểm PNG`
- [5] `1fc3b5b` `feat(C5): [5] assistant trỏ được sang bridge (test tích hợp Codex giả), dev.ps1 -Bridge, test-all có ai-bridge`
- [4] `a2fbb83` `fix(C5): [4] (sửa) ai-bridge đọc ảnh Codex thật ở generated_images/<thread>, chạy thật đạt (~35 s)`
- [6] Đã viết [ADR-0019](../../04-decisions/0019-cockpit-and-ai-bridge.md), cập nhật ADR-0018,
  tài liệu [assistant](../../03-services/assistant.md), [ai-bridge](../../03-services/ai-bridge.md),
  [cài đặt máy dev](../../setup/local-environment.md#trợ-lý-ai-c5-c6), bản đồ code và quy trình giao việc.
  Bước [6] và báo cáo chưa commit theo yêu cầu của hung.

## Test

Kết quả kiểm tra trong các bước triển khai trên nhánh này.

| Phạm vi | Lệnh | Kết quả |
|---|---|---|
| `services/assistant` | `uv run pytest` | 202 đạt, 1 test live không được chọn. Có kiểm tra Cockpit trả 503 hoặc quá giờ, chuyển sang DeepSeek và ghi đúng provider. |
| `services/ai-bridge` sau bản sửa [4] | `uv run pytest` | 85 đạt, gồm 33 ca ảnh và 4 ca tích hợp C5/C6 qua HTTP trên localhost với Codex giả, cả JSON và SSE. |
| Hai service | `uv run ruff check` trong từng thư mục | Sạch. |
| Script | Kiểm tra cú pháp PowerShell và `bash -n scripts/test-all.sh`, chạy thử với lệnh mở tiến trình giả lập | Mặc định mở 4 backend, thêm `-Bridge` mở đúng 1 bridge. Cả hai script test-all có pytest và Ruff cho bridge. |
| Tài liệu [6] | `git diff --check` và kiểm tra Markdown bằng Python | Liên kết nội bộ hợp lệ, ví dụ chat qua được `ChatRequest`, cấu hình khớp mã nguồn và file mẫu. |

Cả hai bộ pytest có cảnh báo Starlette về `TestClient` với httpx. Do worktree thiếu `services/gateway/.env`,
đã kiểm tra từng service theo mục 5 của kế hoạch, chưa chạy trọn `scripts/test-all.ps1`.

**hung chạy bridge với Codex thật ngày 23/12/2026**. Sau bản sửa `a2fbb83`, cả ba lượt đều đạt.

| Lượt thử | Thời gian |
|---|---:|
| Chat | 4,9 s |
| Gọi công cụ với `tool_choice=required` | 4,5 s |
| Tạo ảnh qua `/v1/images/generations` | 35 s |

Sửa ảnh và stream qua bridge đã được kiểm tra bằng Codex giả. Không có số đo thực tế cho hai trường hợp này.

## Tiêu chí xong (chép từ kế hoạch, đánh dấu)

- [x] `LLM_PROVIDER=cockpit`: chat C5 + nhập C6 đi qua Cockpit; Cockpit lỗi thì DeepSeek trả lời trong cùng lượt, ghi đúng provider.
- [x] Bridge: chat (tools, json schema, ảnh đầu vào), stream, tạo / sửa ảnh, lỗi đúng mã; chỉ localhost + khoá; bật Codex khi cần, tắt khi rảnh.
- [x] `LLM_PROVIDER=bridge` chạy được; `dev.ps1 -Bridge`; test-all có bridge; docs + ADR.

## Lệch kế hoạch

- [4] Lần tạo ảnh thật đầu tiên trả 502 vì Codex lưu PNG vào `generated_images/<threadId>/` thay vì
  `out.png`. Sau [5], hung yêu cầu sửa riêng bước [4]. Bridge ưu tiên đường dẫn do sự kiện báo,
  sau đó tìm PNG mới nhất của lượt trong đúng thư mục thread, cuối cùng thử `out.png` trong thư mục tạm.
  Bridge kiểm chữ ký PNG trước khi trả ảnh.
- [5] hung chạy ba lượt thật và cung cấp kết quả cho báo cáo.
- [6] Theo yêu cầu bổ sung của hung, hai README ghi quy định khi Codex hết lượt hoặc credit và cách
  chuẩn bị kế hoạch giao AI. Mẫu kế hoạch thêm một dòng cho **Tham khảo GitHub** và **Thiết kế giao diện**.
  Codex không commit, push hoặc merge.

## Câu hỏi còn mở

Không.

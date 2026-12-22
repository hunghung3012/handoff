# Báo cáo: Não trợ lý AI chạy bằng Codex CLI (GPT-6.3 Astra), DeepSeek dự phòng tự động
Nhánh: `feat/C5-codex-provider` · Base: `30cf42d` (main sau khi gộp streaming + quy trình Codex)

Cách làm (quy trình README "Quy trình làm việc với AI"): Claude lập kế hoạch, tự đo bước [0] và chạy thật [6];
Codex (cuộc **"C5: Codex provider"**, `01a29d9b-6499-7e82-b0ee-5d9bb91c908b`, `gpt-6.3-astra`, thư mục `handoff-codex`)
code [1]–[5], [7]; Claude xem diff, chạy test, commit từng bước. Effort của cuộc Codex: [1], [2] `low` (mặc định cũ),
từ [3] `high` (hung chốt 22/12).

## Commit theo bước
- [plan] `c01003e` docs(C5): [plan] kế hoạch
- [0] `3e8e651` chore(C5): [0] đo giao thức codex app-server (script + kết quả) · `785a545` (sửa) ruff
- [1] `e5c1827` refactor(C5): [1] bỏ Haiku khỏi danh sách model của cổng
- [2] `46e0591` feat(C5): [2] raw gắn tên nhà cung cấp
- [3] `1f7084e` feat(C5): [3] CodexAppServerProvider
- [4] `d0ef563` feat(C5): [4] FallbackProvider
- [5] `c7f09d3` feat(C5): [5] ghi đúng model đã trả lời; /health; .env.example
- [7] `de3392d` docs(C5): [7] ADR-0018; docs assistant + máy dev
- [6] chạy thật (không commit bí mật), ảnh + report ở commit `[report]`

## Đo giao thức [0]
Xem [`C5-codex-provider-protocol/README.md`](C5-codex-provider-protocol/README.md): model `gpt-6.3-astra`; lượt đơn
~4–6 s, chữ chạy dần (53–99 delta / lượt); `outputSchema` ép đúng JSON; ảnh đọc được (đường dẫn hoặc data URL);
effort low không có suy nghĩ; không có cờ tắt hẳn shell → chặn ở client (`turn/interrupt`) + sandbox chỉ đọc, tắt mạng.

## Test
`services/assistant`: `uv run pytest -q` → **192 passed** (1 deselected live) · `uv run ruff check` sạch.
Chỉ sửa service assistant → không cần test-all theo PROTOCOL; vẫn chạy `scripts/test-all.ps1` 1 lần sau khi gộp main.

## Chạy thật [6] (22/12/2026, máy hung)
Assistant của nhánh (cổng 8013, `LLM_PROVIDER=codex`, `CODEX_REASONING_EFFORT=low`, dự phòng `gateway` +
`deepseek-v4.1-flash`), gateway + app của main (8090 / 5180), dự án "Phong 2", yêu cầu mẫu của kế hoạch streaming.

| Lượt | Thời gian | Model ghi trong tin | Ghi chú |
|---|---:|---|---|
| Chat: lượt hỏi (app, 400 px) | **17 s** | `codex:gpt-6.3-astra` | 17 sự kiện WS; bước "Đang đọc yêu cầu" → chữ chạy dần + khung xương câu hỏi → 4 câu hỏi lựa chọn. DeepSeek cùng yêu cầu (20/12): ~59 s. |
| Chat: lượt gợi ý (API) | **25 s** | `codex:gpt-6.3-astra` | `stage=review`, 2 dòng vật liệu hợp lệ. |
| Nhập vật liệu AI, file `A01-bao-gia-dai-ly-gach-son.xlsx` (API) | **24 s** | `codex:gpt-6.3-astra` | Ghép cột Tên / ĐVT / Đơn giá / Ghi chú, 8 dòng (3 nhập được ngay), hỏi lại chỗ thiếu. |
| Dự phòng: `CODEX_BIN=codex-khong-co` | **17 s** | `gateway:deepseek-v4.1-flash` | Log: "Chuyển từ codex sang gateway do Không tìm thấy Codex…"; `/health` báo `codex.found=false`. |

Ảnh: `C5-codex-provider-images/codex-400-running-6s.png` (bước đang chạy), `codex-400-running-15s.png` (chữ chạy +
khung xương câu hỏi), `codex-400-done.png`. Không có dòng suy nghĩ (effort low, đúng như đo ở [0]).

## Tiêu chí xong
- [x] `LLM_PROVIDER=codex`: chat gợi ý và nhập vật liệu trả lời bằng GPT-6.3 Astra, tin ghi `codex:gpt-6.3-astra`.
- [x] Chữ chạy dần, có bước + khung xương như streaming hiện tại.
- [x] Codex không chạy được lệnh / sửa file: sandbox chỉ đọc + tắt mạng + approval never + client ngắt lượt khi thấy item lệnh (có test với app-server giả).
- [x] Codex lỗi / không có → tự trả lời bằng DeepSeek, ghi đúng model; `LLM_FALLBACK_PROVIDER=none` → báo lỗi (test).
- [x] `LLM_PROVIDER=gateway` chạy như cũ; Haiku không còn trong danh sách.
- [x] Test + ruff sạch; report có bảng đo [0] và số đo [6].

## Lệch kế hoạch
- [0] Claude tự đo (sandbox của Codex tắt mạng). Ảnh gửi bằng data URL thay file tạm (đo được ở [0]).
- [3] Không phát `thinking` (effort low không có reasoning delta); lượt lỗi thì đóng phiên app-server để lượt sau mở lại sạch.
- [4] Làm luôn phần cấu hình của [5] (factory cần); `OpenAICompatProvider` ghi `Completion.provider/model`.
- [5] `.env.example` giữ mặc định `LLM_PROVIDER=gateway` (máy khác không có Codex); bật `codex` ở `.env` riêng máy hung. Kế hoạch [5] sửa theo.

## Câu hỏi còn mở
- Chuyển sang DeepSeek **giữa** một lượt đã có chữ chạy dần của Codex: phần chữ mới của DeepSeek không khớp phần đã
  hiện nên tạm ngừng chạy chữ tới khi có kết quả cuối (không sai dữ liệu). Chưa gặp khi chạy thật.
- `ephemeral: true` chạy tốt (thread không lưu vào app Codex) nếu sau này các cuộc của trợ lý làm rối app — hiện để
  `false` theo ý hung.
- Có Codex nhưng thiếu key cổng DeepSeek: `/health` vẫn `configured=true`, khởi tạo dự phòng sẽ lỗi → đặt `LLM_FALLBACK_PROVIDER=none` (đã ghi trong `.env.example`).

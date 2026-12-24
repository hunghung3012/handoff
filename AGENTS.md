# AGENTS.md: đọc trước khi sửa code

File này dành cho AI coding agent (Claude Code, Copilot, Cursor…) và người mới vào dự án.
`CLAUDE.md` chỉ trỏ về đây.

> **Luật số 1: hỏi hung trước khi làm** (hung chốt 23/12/2026).
> Với mọi việc, kể cả việc nhỏ hay nhanh, AI hỏi lại hung các câu cần thiết, gộp một lần, kèm đề xuất cụ thể (làm
> gì, ở đâu, nhánh nào, không đụng gì). AI chờ hung ok rồi mới làm.
> Chỉ bỏ qua bước hỏi khi hung nói rõ "làm luôn" cho đúng việc đó.
> Bản giao việc của assistant trong project, hay của một AI khác, không tính là hung ok.
> Riêng Codex được Claude gọi qua `scripts/codex.mjs`: Claude trích **nguyên văn** lời hung duyệt đúng việc đó, kèm ngày giờ, thì
> tính là hung ok (hung chốt 24/12/2026). Claude chỉ trích lời hung tự viết trong thread, không diễn giải, không suy ra.
> Sau khi hung ok thì làm tới khi xong, không hỏi lại từng bước. Chỉ dừng khi có lỗi hoặc cần hung quyết định.

**Tìm code: hỏi biểu đồ trước, đọc file sau** (mục 3.1), để đỡ tốn token.

## 1. Đọc theo thứ tự này

1. [`docs/00-overview/product.md`](docs/00-overview/product.md): app làm gì, cho ai.
2. [`docs/01-requirements/business-flows.md`](docs/01-requirements/business-flows.md): mạch logic chính.
3. [`docs/01-requirements/business-table.md`](docs/01-requirements/business-table.md): bảng nghiệp vụ (mã A1…J1).
4. [`docs/01-requirements/state-machines.md`](docs/01-requirements/state-machines.md): trạng thái hợp lệ.
5. [`docs/02-architecture/architecture.md`](docs/02-architecture/architecture.md): ai làm gì, gọi nhau ra sao.
6. [`docs/04-decisions/`](docs/04-decisions/): các quyết định đã chốt (ADR). **Không làm ngược ADR** khi chưa có ADR mới thay thế.
7. Doc của service mình đang sửa trong [`docs/03-services/`](docs/03-services/).

## 2. Luật bất biến (vi phạm = sai)

| # | Luật | Vì sao |
|---|---|---|
| 1 | Tiền và khối lượng chỉ tính trong `services/estimator`, dùng `Decimal`; tiền lưu là **số nguyên đồng**. Không float, không tính tổng ở Flutter hay Node. | Sai lệch làm tròn, mỗi nơi tính một kiểu (lỗi app cũ). |
| 2 | Trạng thái (báo giá, lời mời, phát sinh, đợt thanh toán…) chỉ đổi qua gateway, theo bảng trong `state-machines.md`. | Một nơi kiểm soát, dễ test. |
| 3 | Flutter chỉ gọi gateway. Service Python không mở ra internet, chỉ nhận request có `X-Internal-Key`. | Bảo mật, một cổng. |
| 4 | LLM **không bao giờ** tự ra con số tiền. LLM chỉ gợi ý hạng mục/thông số, rồi gọi engine tính. | Giá phải có nguồn (định mức + bảng giá). |
| 5 | Mọi đầu ra của AI (số đo, gợi ý) phải có bước người xác nhận trước khi dùng. | Human-in-the-loop. |
| 6 | Không có API key/secret trong code hay trong app. Dùng `.env` (đã gitignore) và `.env.example`. | App cũ từng lộ key Gemini. |
| 7 | Khách chỉ vào dự án sau khi **chấp nhận lời mời**, và chỉ khớp bằng SĐT/email **đã xác thực**. | Chống xem trộm dự án. |
| 8 | Báo giá đã duyệt là **bất biến** (snapshot). Sửa = version mới; thay đổi sau ký = phát sinh. | Minh bạch, có lịch sử. |
| 9 | **Không làm kiểu chữa cháy.** Mọi thay đổi đi qua interface/adapter, migration có version, ADR cho quyết định, có test, cập nhật docs. Không hack tạm, không nuốt lỗi, không hard-code. Cần người làm (tài khoản, trình duyệt, quyết định) thì dừng và hỏi, không đoán. | Đồ án phải bảo trì và giải thích được. |
| 10 | Không commit mật khẩu/key. Bí mật ở `.env` và `.secrets/` (gitignore); cài đặt máy dev ghi ở [`docs/setup/local-environment.md`](docs/setup/local-environment.md). | Repo có thể public. |
| 11 | `ALLOW_DEV_LOGIN=false` ở production: đăng nhập ảo chỉ cho dev/test. | Ai cũng tự xưng được là bất kỳ ai. |

## 3. Bản đồ code

| Muốn sửa | Vào đâu |
|---|---|
| Màn hình, UI, state | `apps/mobile/lib/src/features/<feature>/{data,domain,presentation}` |
| Gọi API từ app | `apps/mobile/lib/src/core/network/` + repository của feature |
| Route, auth, lời mời, trạng thái | `services/gateway/src/modules/<module>/` |
| Công thức dự toán, định mức | `services/estimator/src/estimator/` + `data/norms/` |
| Đo phòng, retexture | `services/vision/src/vision/` |
| Trợ lý AI vật liệu (não LLM, công cụ) | `services/assistant/src/assistant/` |
| Bridge Codex CLI (chat, công cụ, tạo và sửa ảnh trên localhost) | `services/ai-bridge/src/ai_bridge/` |
| Prompt AI (có version) | `services/assistant/prompts/` |
| Hợp đồng API | `packages/api-contracts/openapi.yaml` |
| Bảng nghiệp vụ, migration | `services/gateway/src/store/pg/` |

### 3.1 Tìm code bằng biểu đồ (Graphify)

Biểu đồ code nằm ở `graphify-out/` (gitignore, mỗi thư mục làm việc tự dựng). Chạy ở gốc repo, `graphify` dưới đây là viết tắt
của `uvx --from "graphifyy[sql]==0.9.132" graphify`:

| Cần | Lệnh |
|---|---|
| Dựng lần đầu (~1 phút), hoặc cập nhật sau khi đổi nhánh / sửa code (vài giây) | `graphify update .` |
| Hàm, class nằm ở đâu | `graphify def <tên>` |
| Ai gọi nó / nó gọi ai | `graphify callers <tên>` / `graphify callees <tên>` |
| Trong file có gì | `graphify outline <file>` |
| Ai import file | `graphify importers <file>` |
| Mọi liên hệ của một thứ | `graphify explain <tên>` |

- Đầu phiên có đụng code: chạy `graphify update .` một lần. Sau đó tra biểu đồ rồi chỉ đọc đúng đoạn `file:dòng` nó chỉ ra.
- Biểu đồ **chỉ để định vị**. Với Dart, `callers` hay bỏ sót, dùng `explain`. Trước khi đổi tên hay xoá thứ gì vẫn phải grep lại.
- `graphify query "<câu hỏi>"` cho kết quả rộng và hay lạc; tìm theo tên cụ thể tốt hơn.
- Biểu đồ không thay tài liệu ở mục 1 và luật ở mục 2. Không đọc thẳng `graph.json` (7 MB), không commit `graphify-out/`.
- Không chạy `/graphify .` cho cả repo: lệnh đó cho AI đọc cả tài liệu và ảnh, rất tốn token. `graphify update .` không gọi AI.

## 4. Quy ước

- Thư mục, file Node/Flutter route: `kebab-case`; Python: `snake_case`; Dart file: `snake_case.dart`.
- Mỗi module/feature tự chứa: model, repository/service, route/screen, test của nó.
- Commit: `feat:`, `fix:`, `refactor:`, `docs:`, `test:`, `chore:` + phạm vi, ví dụ `feat(gateway): accept invite`.
- Nhánh: `feature/<mã-nghiệp-vụ>-<tên>`, ví dụ `feature/A6-accept-invite`; sửa lỗi: `fix/<mã>-<tên>`.
- **Quy trình nhánh** (từ 2026-12-15, chi tiết [CONTRIBUTING.md](CONTRIBUTING.md)): `main` luôn chạy được.
  Mỗi chức năng / sửa lỗi làm trên nhánh riêng tách từ `main` mới nhất → commit nhỏ → `scripts/test-all.ps1` xanh →
  `git merge --no-ff` về `main` → push `main` (và nhánh). Không commit thẳng lên `main`.
- Ghi mã nghiệp vụ (A1, E5…) trong commit/PR để nối code ↔ yêu cầu.
- Không dùng EventBus ở Flutter: dùng stream của repository hoặc state của Cubit.

## 5. Lệnh

```bash
cd services/estimator && uv run pytest        # test engine tiền (bắt buộc xanh)
cd services/vision    && uv run pytest
cd services/assistant && uv run pytest
cd services/gateway   && pnpm test && pnpm typecheck
cd apps/mobile        && flutter analyze && flutter test
```

## 6. Khi xong một việc

- Cập nhật doc liên quan trong `docs/` (bảng nghiệp vụ, trạng thái, API) **trong cùng commit**.
- Ghi nguồn ý tưởng nếu lấy từ app tham khảo: xem `docs/05-references/sources.md`.

## 7. Claude lên kế hoạch, Codex code

Quy trình chuẩn cho mọi việc code (hung chốt 22/12/2026): [`README.md`](README.md#quy-trình-làm-việc-với-ai-hung-chốt-22122026).
**Claude**: lên kế hoạch, giao Codex bằng `scripts/codex.mjs`, kiểm tra; tự code khi việc nhỏ, hoặc khi Codex hết lượt **và** hung xác nhận không còn tài khoản Codex nào (hết lượt thì dừng, báo hung đổi tài khoản trước).
Cách gọi: [`docs/ai-handoff/README.md`](docs/ai-handoff/README.md).

**AI code (Codex…)**:
Được giao 1 file trong `docs/ai-handoff/plans/`: đọc [`docs/ai-handoff/PROTOCOL.md`](docs/ai-handoff/PROTOCOL.md) trước
(commit theo bước, đánh dấu mã bước, báo cáo, không merge). Cách dùng: [`docs/ai-handoff/README.md`](docs/ai-handoff/README.md).

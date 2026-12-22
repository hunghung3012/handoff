# AI handoff: 1 AI lên kế hoạch + review, 1 AI code

Cách làm (hung chốt 18/12/2026, để tiết kiệm token): AI "kiến trúc" (Claude ở thread dự án) đọc code, viết **kế hoạch**
chi tiết; AI "code" (phiên khác, model rẻ hơn được) làm đúng kế hoạch trên nhánh riêng; AI kiến trúc **review** theo
từng commit rồi mới merge vào `main`.

| File | Ai viết | Nội dung |
|---|---|---|
| [`PROTOCOL.md`](PROTOCOL.md) | cố định | Luật chung cho AI code: nhánh, commit theo bước, đánh dấu, báo cáo, khi nào dừng hỏi. Mọi kế hoạch đều dựa vào file này. |
| `plans/<mã>-<tên>.md` | AI kiến trúc | 1 file / việc, theo mẫu [`plans/_TEMPLATE.md`](plans/_TEMPLATE.md). Chỉ ghi phần riêng của việc đó. |
| `reports/<mã>-<tên>.md` | AI code | Báo cáo khi xong (mẫu trong PROTOCOL mục 6). AI kiến trúc đọc file này trước khi review. |

## Claude giao việc cho Codex (từ 22/12/2026)

Hai quy định hung chốt ngày 22/12/2026 áp dụng trong suốt quá trình giao việc.

- **Codex hết lượt hoặc hết credit** thì Claude phải **DỪNG** và báo hung đổi sang tài khoản Codex khác.
  Chỉ khi hung xác nhận không còn tài khoản Codex nào thì Claude mới được tự code phần đã giao.
- **Trước khi lên kế hoạch cho tính năng lạ hoặc phức tạp**, Claude phải nghiên cứu các dự án mã nguồn mở
  trên GitHub. Trong mục **Tham khảo GitHub**, dẫn link, so sánh cách làm, kiến trúc và đánh đổi giữa các
  phương án, rồi giải thích vì sao chọn cách phù hợp với Handoff. Mọi kế hoạch giao AI khác phải có mục
  **Thiết kế giao diện** mô tả màn hình, thao tác và trạng thái, hoặc ghi rõ nếu giao diện giữ nguyên.

**Trước mỗi lần giao việc hoặc nhắn Codex**, Claude báo một dòng trong thread dự án theo mẫu
`🤖 Giao Codex: <việc>` để hung biết. Quy ước này áp dụng cả khi nhắn tiếp để sửa một bước.

Claude gọi Codex bằng [`scripts/codex.mjs`](../../scripts/codex.mjs), hung không phải dán prompt. Script đi qua
`codex app-server` nên hung thấy cuộc trò chuyện trong app Codex. Đừng dùng `codex exec`: app ẩn các cuộc đó.

**Một thư mục cố định:** `D:\GraduationProject\DATN\handoff-codex`, là git worktree của repo này. Script luôn mở Codex ở đó,
nên mọi cuộc nằm chung một chỗ trong app, và Codex không đụng vào `handoff` hay `handoff-main`.

- Mỗi lúc chỉ một việc dùng thư mục này. Trước khi giao: `git -C ../handoff-codex status -sb`. Còn thay đổi chưa commit, hoặc đang
  ở nhánh của việc khác chưa xong, thì chờ hoặc hỏi, không đổi nhánh đè lên.
- Một nhánh chỉ mở được ở một worktree, nên nhánh đang làm phải mở ở `handoff-codex`. Xong việc thì
  `git switch --detach origin/main` để trả chỗ.
- Tạo lại nếu mất: `git worktree add --detach ../handoff-codex origin/main`, rồi `uv sync` (từng service Python),
  `pnpm install --frozen-lockfile` (gateway), `flutter pub get` (mobile). Đổi thư viện thì Claude chạy lại các lệnh này.

**Cách gọi** (Bash, đứng ở `handoff-codex`):

```bash
git fetch origin main && git switch -c feature/<mã>-<tên> origin/main     # rồi commit file kế hoạch
node scripts/codex.mjs start --name "<mã>: <tên việc>" --write \
  --dir "$LOCALAPPDATA/uv/cache" --dir "C:/flutter/bin/cache" \
  "Đọc AGENTS.md, docs/ai-handoff/PROTOCOL.md, rồi làm đúng bước [1] của docs/ai-handoff/plans/<mã>-<tên>.md. Không commit. Chỗ nào không khớp thì dừng và hỏi." </dev/null
node scripts/codex.mjs send <mã cuộc> --write --dir … "Sửa: …"            # nhắn tiếp đúng cuộc đó
node scripts/codex.mjs list                                               # các cuộc trong thư mục cố định
```

- Mỗi việc một cuộc, có `--name` rõ ràng. Lượt dài thì chạy nền; quá `--minutes` (mặc định 30) script tự dừng lượt.
- Model mặc định `gpt-6.3-astra`; đổi bằng `--model` lúc `start` rồi giữ nguyên cả cuộc. Mức suy nghĩ mặc định `high` (hung chốt 22/12/2026 cho mọi cuộc Codex làm việc với Claude), đổi bằng `--effort`. Trợ lý AI trong app vẫn `low` (cấu hình riêng).
- Đừng để hai bên cùng nhắn vào một cuộc trong lúc Codex đang chạy.

**Quyền:** không có `--write` thì Codex chỉ đọc. Có `--write` thì sửa được trong `handoff-codex`, mạng tắt (`--network` để bật).
Codex báo thiếu quyền ghi thư mục nào thì cho bằng `--dir` (hung đã đồng ý), trừ `.git`, `.secrets`, `.codex` và chỗ chứa khoá.
Không dùng chế độ bỏ sandbox. Đã thử 22/12/2026, hai `--dir` ở trên đủ để Codex tự chạy `uv run pytest`, `pnpm typecheck`,
`flutter analyze --no-pub` và `flutter test --no-pub`.

**Commit do Claude làm:** sandbox chặn Codex ghi `.git`. Mỗi bước: Codex sửa và chạy test → Claude xem `git diff`, kiểm test →
Claude commit theo mã bước. Cho Codex sửa một bước tối đa 2 lần. Nếu vẫn sai hoặc không thực hiện được,
Claude báo hung phần còn vướng.

## Prompt dán cho AI code khác (chỉ đổi tên file kế hoạch)

```
Đọc AGENTS.md, docs/ai-handoff/PROTOCOL.md, rồi làm đúng docs/ai-handoff/plans/<mã>-<tên>.md.
Không làm ngoài phạm vi kế hoạch. Chỗ nào kế hoạch không ghi hoặc không khớp code thì dừng và hỏi.
```

## Prompt nhờ AI kiến trúc review

```
Review nhánh <tên nhánh> theo docs/ai-handoff/plans/<mã>-<tên>.md và reports/<mã>-<tên>.md.
```

AI kiến trúc review bằng: `git log --oneline main..<nhánh>` (từng bước), `git diff main...<nhánh> -- <file>` theo bước,
đối chiếu "Tiêu chí xong" của kế hoạch, chạy `scripts/test-all.ps1`, mở app xem thử. Ổn thì merge `--no-ff` vào `main`;
chưa ổn thì ghi mục "Review" vào cuối file report (bước nào, sai gì, sửa thế nào) để AI code sửa đúng commit đó.

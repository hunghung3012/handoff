# AI handoff: 1 AI lên kế hoạch + review, 1 AI code

Cách làm (hung chốt 18/12/2026, để tiết kiệm token): AI "kiến trúc" (Claude ở thread dự án) đọc code, viết **kế hoạch**
chi tiết; AI "code" (phiên khác, model rẻ hơn được) làm đúng kế hoạch trên nhánh riêng; AI kiến trúc **review** theo
từng commit rồi mới merge vào `main`.

| File | Ai viết | Nội dung |
|---|---|---|
| [`PROTOCOL.md`](PROTOCOL.md) | cố định | Luật chung cho AI code: nhánh, commit theo bước, đánh dấu, báo cáo, khi nào dừng hỏi. Mọi kế hoạch đều dựa vào file này. |
| `plans/<mã>-<tên>.md` | AI kiến trúc | 1 file / việc, theo mẫu [`plans/_TEMPLATE.md`](plans/_TEMPLATE.md). Chỉ ghi phần riêng của việc đó. |
| `reports/<mã>-<tên>.md` | AI code | Báo cáo khi xong (mẫu trong PROTOCOL mục 6). AI kiến trúc đọc file này trước khi review. |

## Prompt dán cho AI code (chỉ đổi tên file kế hoạch)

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

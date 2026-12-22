# PROTOCOL: luật cho AI code làm theo kế hoạch

Áp dụng cho mọi file trong `docs/ai-handoff/plans/`. Kế hoạch ghi khác thì theo kế hoạch. Luật trong `AGENTS.md`
(luật 1–11) luôn đứng trên file này.

**Codex được Claude gọi qua `scripts/codex.mjs`:** Claude đã mở sẵn đúng nhánh và sẽ tự commit, push. Bỏ qua mọi lệnh git ghi
(`checkout`, `pull`, `commit`, `push`) ở mục 1, 2, 5. Mỗi lượt chỉ làm đúng bước được giao, chạy test của phần đã sửa
(Flutter thêm `--no-pub`), rồi báo: file đã sửa, test đã chạy, chỗ lệch kế hoạch, thư mục cần thêm quyền.
Các luật còn lại giữ nguyên.

## 1. Trước khi code
1. `git checkout main && git pull`. Tạo nhánh đúng tên kế hoạch ghi (mục "Nhánh"). Không làm trên `main`.
2. Đọc hết kế hoạch + các file trong mục "Hiện trạng code" của nó. Thấy code khác mô tả (tên hàm, đường dẫn, hành vi)
   → **dừng, hỏi**, ghi rõ chỗ khác. Không tự đoán cách khác.
3. Chỉ sửa các file / thư mục kế hoạch cho phép (mục "Phạm vi"). Cần sửa ngoài phạm vi → hỏi trước.

## 2. Commit theo bước (để review từng đoạn)
- Kế hoạch chia bước có mã `[1]`, `[2]`, `[2.1]`… **Mỗi bước 1 commit**, đúng thứ tự, message:
  `<loại>(<mã nghiệp vụ>): [<mã bước>] <việc>`; ví dụ `feat(B6): [3.2] khối tình trạng tường trong thẻ phòng`.
  Loại: `feat` / `fix` / `refactor` / `test` / `docs` / `chore` (như AGENTS.md mục 4).
- Sửa lại 1 bước đã commit: fixup vào đúng commit đó (`git commit --fixup <hash>` + `git rebase -i --autosquash main`
  nếu môi trường cho phép, không thì commit mới cùng mã bước, message thêm `(sửa)`). Không commit "fix" chung chung.
- Làm khác kế hoạch ở bước nào: thân commit của bước đó có dòng `Lệch kế hoạch: <gì> — <vì sao>`.

## 3. Đánh dấu trong code
- Class / hàm / route / migration **mới hoặc sửa lớn**: 1 dòng doc comment có mã bước, vd.
  `/// B6 [3.3]: tóm tắt tình trạng tường ở tab Dự toán.` Không rải comment từng dòng, không để `TODO` không chủ.
- Không format lại / đổi tên / dời code không liên quan: diff chỉ chứa phần của kế hoạch.

## 4. Test, docs
- Test kế hoạch ghi là bắt buộc. Thêm test cho nhánh xử lý lỗi mình viết.
- Docs ghi trong kế hoạch sửa **cùng commit** với code của bước đó, hoặc bước `docs` riêng nếu kế hoạch tách.
- Trước khi báo xong, chạy test **theo phần đã sửa** (hung chốt 18/12/2026):
  - chỉ sửa `apps/mobile` (giao diện): `flutter analyze` sạch + `flutter test` xanh là đủ, **không** cần `test-all`;
  - chỉ sửa 1 service: test của service đó (`uv run pytest` / `pnpm test` + `pnpm typecheck`, gateway có đổi store /
    migration thì thêm `pnpm test:pg`);
  - sửa từ 2 phần trở lên, đổi API / hợp đồng / migration: `scripts/test-all.ps1` xanh.
  Không chạy lại nhiều lần: sửa xong hết rồi chạy 1 lần cuối.

## 5. Khi xong
- Push nhánh: `git push -u origin <nhánh>`. **Không merge vào `main`, không push `main`, không xoá nhánh.**
- Viết `docs/ai-handoff/reports/<cùng tên file kế hoạch>` (mẫu mục 6), commit `docs(<mã>): [report] báo cáo`, push.

## 6. Mẫu báo cáo
```
# Báo cáo: <tên kế hoạch>
Nhánh: <nhánh> (đã push, chưa merge) · Base: <hash main lúc tạo nhánh>
## Commit theo bước
- [1] <hash> <message>
- [2] <hash> <message>
## Test
Test đã chạy: <lệnh> → xanh (<số> test) · analyze / typecheck: sạch
## Tiêu chí xong (chép từ kế hoạch, đánh dấu)
- [x] …
## Lệch kế hoạch
- [bước] <gì> — <vì sao>   (không có thì ghi "Không")
## Câu hỏi còn mở
- …
```

## 7. Dừng và hỏi khi
- Kế hoạch thiếu / mâu thuẫn / không khớp code.
- Cần đổi API, schema DB, migration, file ngoài phạm vi, hoặc thêm thư viện.
- Test cũ đỏ không liên quan đến việc của mình.
- Cần tài khoản, key, dữ liệu thật, hoặc thao tác không hoàn tác được.

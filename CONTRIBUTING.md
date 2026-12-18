# Đóng góp code (quy trình nhánh)

`main` luôn chạy được: mọi thứ trên `main` đã qua test của phần mình sửa (chỉ giao diện: `flutter analyze` + `flutter test`;
nhiều phần / API / migration: `scripts/test-all.ps1`). Luật code: [AGENTS.md](AGENTS.md).

## Mỗi chức năng / sửa lỗi
```powershell
git switch main; git pull --ff-only                      # bắt đầu từ main mới nhất
git switch -c feature/B2-photo-upload-progress           # hoặc fix/<mã>-<tên>
# … sửa code + test + doc trong cùng commit, commit nhỏ theo phần: feat(B2): …, fix(C1): …
powershell -File scripts/test-all.ps1                    # phải "Tất cả test xanh."
git switch main; git pull --ff-only
git merge --no-ff feature/B2-photo-upload-progress       # giữ lịch sử nhánh trong main
powershell -File scripts/test-all.ps1                    # chạy lại sau khi merge
git push origin main feature/B2-photo-upload-progress
```

- Tên nhánh: `feature/<mã nghiệp vụ>-<tên-ngắn>` (mã trong `docs/01-requirements/business-table.md`),
  `fix/<mã>-<tên>`, việc chung (tài liệu, công cụ): `chore/<tên>`.
- Commit: `feat|fix|refactor|docs|test|chore(<mã hoặc phạm vi>): <mô tả>`.
- Xung đột khi merge: rebase nhánh lên `main` (`git rebase main`) rồi chạy lại test, không sửa tay trên `main`.
- Không commit bí mật (`.env`, `.secrets/`), xem AGENTS.md luật 10.

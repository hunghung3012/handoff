# Báo cáo: Bộ file mẫu thử Import vật liệu (theo mẫu + qua AI)
Nhánh: `chore/C6-material-import-samples` (đã push, chưa merge) · Base: `0eefdf4`

## Commit theo bước
- [1] `ec8af49` `chore(C6): [1] script sinh bộ file mẫu thử Import vật liệu`
- [2] `4486d56` `chore(C6): [2] sinh 23 file mẫu và README`
- [3] `083a35c` `test(C6): [3] kiểm thử 23 file mẫu với parse_template và extract_tables`
- [4] `9be0a9f` `docs(C6): [4] cập nhật c1-material-import.md và data/README.md`

## Test
- `services/estimator`: `ruff check scripts tests` sạch; `pytest tests/test_import_samples.py` 25 passed; toàn bộ `pytest` 107 passed.
- `scripts/test-all.ps1`: `gateway` xanh (141 passed, 1 skipped), `gateway (postgres)` xanh (142 passed), `mobile` xanh (108 passed), `flutter analyze` sạch, `pnpm typecheck` sạch. Phần gọi `uv` cho Python không chạy được vì môi trường shell không có `uv` trên PATH.
- Chạy trực tiếp `.venv\Scripts\pytest.exe -q` cho 3 service Python: `estimator` 107 passed, `vision` 36 passed, `assistant` 17 passed (1 deselected `-m live`).
- Tổng: 410 test xanh (142 gateway Postgres + 108 mobile + 107 estimator + 36 vision + 17 assistant).

## Tiêu chí xong
- [x] Đủ 8 file T, 9 file E, 6 file A, đúng tên; script chạy lại sinh ra đúng tập file đó.
- [x] Mọi file T nhập được đúng số dòng; mọi file E ra đúng lỗi như bảng (test chứng minh).
- [x] PDF hiển thị đúng tiếng Việt có dấu (`extract_tables` đọc ra đầy đủ chữ có dấu từ `T07-pdf-co-chu.pdf` và `A03-ncc-pdf-2-trang.pdf`).
- [x] README đủ 3 bảng + mục Thử tay, viết theo những gì người dùng thấy trên app.
- [x] Không file nào trong `src/`, gateway, assistant, mobile bị sửa (`git diff --stat main...` chỉ có các file ở mục 2).
- [x] Báo cáo `docs/ai-handoff/reports/C6-material-import-samples.md` theo PROTOCOL mục 6.

## Lệch kế hoạch
- `[3]` `test_import_samples.py` nạp 10 nhóm thật từ `data/catalog/catalog.json` (`material_categories`) thay vì gọi `_import_categories()`, vì `services/estimator/tests/conftest.py` ép `CATALOG_SOURCE=files` cho mọi file test (trừ `test_catalog_db.py`) nên `_import_categories()` trong pytest chỉ trả về 3 nhóm mẫu ở `data/materials/sample.json`.

## Câu hỏi còn mở
- Không.

# ADR-0005: Monorepo + docs/ là nguồn sự thật

- Trạng thái: Đã chốt (2026-12-11)

## Quyết định
Một repo `handoff` chứa app, các service, hợp đồng API, dữ liệu định mức và `docs/`. AI và người mới đọc `AGENTS.md` → `docs/` trước khi sửa code.

## Hệ quả
Sửa yêu cầu = sửa docs cùng commit với code. CI chạy test cả 3 phần.

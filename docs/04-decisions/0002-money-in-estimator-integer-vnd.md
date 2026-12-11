# ADR-0002: Tiền chỉ tính ở estimator, số nguyên đồng

- Trạng thái: Đã chốt

## Bối cảnh
App cũ tính tổng ở client bằng `double`, quantity là `int` (12,5 m² bị làm tròn). LLM từng tự đoán đơn giá.

## Quyết định
- Mọi phép tính tiền/khối lượng nằm trong `services/estimator`, dùng `Decimal`.
- Tiền lưu và truyền là số nguyên đồng; khối lượng là chuỗi decimal.
- LLM chỉ gợi ý hạng mục/thông số, không ra tiền.

## Hệ quả
Gateway và app chỉ hiển thị. Có test vàng khoá công thức.

# ADR-0012: Đánh giá tình trạng tường bằng model phân loại ViT-B/16 tự train, chạy trong vision

- Trạng thái: Đã chốt cho bản thử nghiệm độc lập (2026-12-17). Cách gắn vào dự án: còn đề xuất.
- Ngày: 2026-12-17

## Bối cảnh
B6 (nhận diện hiện trạng) trong bảng nghiệp vụ ban đầu ghi "Vision LLM". hung đã tự train một model phân loại
8 lớp khuyết tật tường (ViT-B/16 trên BD3 + MBDD2025, test acc 0,939), muốn thử trên ảnh thật trước rồi mới gắn vào
app, giống cách làm chuyển khoản G4. Chi tiết train: [wall-condition-model.md](../03-services/wall-condition-model.md).

## Quyết định
- **Model chạy trong service `vision`** (Python, cùng chỗ với MoGe, dùng chung torch CPU của extra `ml`),
  endpoint nội bộ `POST /wall-condition`; gateway gọi qua `PythonServices.wallCondition` (ADR-0001, luật 3).
- **Interface `WallAssessor`**: `MockWallAssessor` (CI, máy không có torch) và `VitWallAssessor`; chọn bằng
  `WALL_ASSESSOR=mock|vit`. Đổi model (thêm lớp, model khác) = class mới hoặc checkpoint mới, không đổi API.
- **Tiền xử lý khớp lúc train**: ép 512 × 512 → Resize 256 → CenterCrop 224 → chuẩn hoá đọc từ checkpoint.
- **Chia ô**: ngoài nhãn cả ảnh, phân loại từng ô `grid × grid` (1–4, mặc định 3) để khoanh chỗ nghi lỗi, vì model
  học trên ảnh cận còn thợ hay chụp cả mảng tường. Lỗi gợi ý = nhãn khác `Normal` và độ tin cậy ≥ 0,6 (tạm).
- **Chỉ là gợi ý** (luật 5): không lưu, không tự đổi gì trong dự án. Khi tích hợp phải có bước thợ xác nhận / sửa.
  Model không ra số tiền; gợi ý công việc sửa (nếu làm) đi qua catalog + estimator (luật 4).
- **Trọng số không vào git** (`*.pth` đã gitignore, 343 MB). Ghim bằng sha256 trong config (`WALL_MODEL_SHA256`);
  sai bản / thiếu file → vision trả 503 có lý do. Kết quả train (report, confusion matrix, manifest, notebook)
  vào git ở `services/vision/models/wall_quality/`.
- **Bản thử nghiệm**: `POST /v1/wall-condition/assess` (thợ, multipart, ≤ 15 MB) + trang `GET /dev/wall-condition`
  (chỉ khi đăng nhập ảo được phép). Chưa gắn ảnh dự án (B2), chưa có bảng, chưa có màn Flutter.

## Các lựa chọn đã cân nhắc
- **Vision LLM** (như dòng B6 cũ): không cần train, mô tả tự nhiên, nhận được ảnh bất kỳ; nhưng tốn phí mỗi ảnh,
  kết quả khó lặp lại, khó đo độ chính xác. Model tự train đo được (precision/recall/confusion matrix), chạy
  offline trên CPU, và là phần đóng góp riêng của đồ án. Có thể dùng LLM sau như lớp mô tả thêm, không thay model.
- **Chạy model ở Flutter (TFLite / ONNX trên máy)**: nhanh, không cần mạng, nhưng ViT-B 343 MB quá nặng cho app,
  và tách logic khỏi server làm khó cập nhật model. Giữ ở server.
- **Service Python riêng cho model tường**: tách biệt hơn nhưng thêm 1 tiến trình và 1 bản torch nữa. Vision đã có
  torch, cùng loại việc (ảnh), nên gộp; nếu sau này nặng thì tách ra theo cùng interface.
- **Git LFS cho trọng số**: tiện nhưng quota băng thông LFS miễn phí của GitHub nhỏ, mỗi lần CI/clone tốn 343 MB.

## Hệ quả
- Máy chạy model thật cần `uv sync --extra ml` và file `best_model.pth` đúng sha256 (README trong thư mục model).
- Lần gọi đầu chậm hơn (~10 s nạp model + kiểm sha256), sau đó ~3 s/ảnh với lưới 3 × 3 trên CPU.
- Model là tập đóng 8 lớp: ảnh không phải tường vẫn ra 1 trong 8 lớp với độ tin cậy có thể cao. Phải hướng dẫn chụp
  cận và giữ bước người xác nhận; hướng cải thiện ghi ở doc model mục 8.
- Trọng số chỉ nằm trên máy chạy vision (hung chốt 2026-12-17), không đưa lên GitHub Release / HuggingFace.
  Máy khác cần chạy thật thì chép tay file; CI và máy không có file dùng `WALL_ASSESSOR=mock`.
- Việc còn mở: cách gắn vào dự án (xem đề xuất trong doc model).

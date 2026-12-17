# Model đánh giá tình trạng tường (B6)

Thư mục chứa model phân loại chất lượng tường do hung train (bộ DB3-wall-quality).

| File | Nội dung | Commit? |
|---|---|---|
| `best_model.pth` | Trọng số model | Không (gitignore `*.pth`, quá nặng cho git) |
| `split_manifest.csv` | Chia tập train/val/test | Có |
| `training_history.png` | Biểu đồ loss/accuracy khi train | Có |
| `vt_classification_report.txt` | Báo cáo phân loại trên tập test | Có |
| `vt_confusion_matrix.png` | Ma trận nhầm lẫn | Có |
| `vt_results.csv` | Kết quả dự đoán từng ảnh test | Có |

Cách tải trọng số khi máy khác clone repo và cách service `vision` nạp model: sẽ chốt khi tích hợp
(ghi vào `docs/03-services/vision.md` và ADR nếu cần).

## Thông tin đọc từ checkpoint (2026-12-17)

- Kiến trúc: `torchvision.models.vit_b_16`, đầu ra 8 lớp, 85,8 triệu tham số; nạp `strict=True` khớp hết khoá.
- Lớp (đúng thứ tự đầu ra): `Algae, Dampness, Major_Crack, Minor_Crack, Normal, Peeling, Spalling, Stain`.
- Chuẩn hoá ImageNet: mean `[0.485, 0.456, 0.406]`, std `[0.229, 0.224, 0.225]`; ảnh vào 224×224.
- Khoá trong file: `model_state_dict, class_names, arch, mean, std, val_acc` (`val_acc` = 0.9313).
- `best_model.pth`: 343 280 809 byte, sha256 `a439a24223257d12e12ed2cf1131a3cecc1a9fa900a4befb852d7cbdd8c0e121`.
- Dữ liệu: BD3 (Kaggle `praveenkottari/bd3-dataset-for-building-defect-detection`), chia 2709 train / 903 val / 904 test.
- Tập test: accuracy 0.9392, macro F1 0.9375. Nhầm nhiều nhất: Major_Crack ↔ Minor_Crack (11 + 8 ảnh),
  Peeling → Spalling (5).
- Tốc độ trên máy dev (CPU, torch 2.15): ~0,33 s/ảnh.

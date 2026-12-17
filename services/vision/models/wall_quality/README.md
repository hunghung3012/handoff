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

# Model đánh giá tình trạng tường (B6)

Model phân loại 8 lớp khuyết tật tường do hung train (ViT-B/16, BD3 + MBDD2025).
Cách train chi tiết, kết quả và giới hạn: [docs/03-services/wall-condition-model.md](../../../../docs/03-services/wall-condition-model.md).
Quyết định: [ADR-0012](../../../../docs/04-decisions/0012-wall-condition-vit-classifier.md).

| File | Nội dung | Trong git? |
|---|---|---|
| `best_model.pth` | Trọng số model (343 MB) | **Không** (gitignore `*.pth`), chép tay vào đây |
| `code/bd3-train.ipynb` | Notebook train trên Kaggle (GPU T4) | Có |
| `split_manifest.csv` | Chia tập train/val/test: tập, lớp, file đã lưu, file gốc | Có |
| `training_history.png` | Accuracy / loss theo epoch | Có |
| `vt_classification_report.txt` | Precision / recall / F1 trên tập test | Có |
| `vt_confusion_matrix.png` | Ma trận nhầm lẫn tập test | Có |
| `vt_results.csv` | Nhãn thật / nhãn đoán từng ảnh test | Có |

## Trọng số
- `best_model.pth`: 343 280 809 byte, sha256 `a439a24223257d12e12ed2cf1131a3cecc1a9fa900a4befb852d7cbdd8c0e121`.
- Service vision kiểm sha256 này khi nạp (`WALL_MODEL_SHA256`); sai bản hoặc thiếu file → `/wall-condition` trả 503.
- Máy khác clone repo: chép file vào đúng thư mục này (hoặc đặt `WALL_MODEL_PATH`), rồi `uv sync --extra ml`
  và `WALL_ASSESSOR=vit` trong `services/vision/.env`. hung chốt (2026-12-17): file chỉ để trên máy chạy,
  không đưa lên kho tải chung; máy nào cần thì chép tay.

## Thông tin trong checkpoint
- Khoá: `model_state_dict, class_names, arch, mean, std, val_acc`; `arch = vit_b_16`, `val_acc = 0.9313`.
- Lớp (đúng thứ tự đầu ra): `Algae, Dampness, Major_Crack, Minor_Crack, Normal, Peeling, Spalling, Stain`.
- Chuẩn hoá ImageNet: mean `[0.485, 0.456, 0.406]`, std `[0.229, 0.224, 0.225]`; ảnh vào 224 × 224.
- Tập test 904 ảnh: accuracy 0,9392, macro F1 0,9375.

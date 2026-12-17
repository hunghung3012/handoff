# Model đánh giá tình trạng tường (B6)

Tài liệu mô tả **cách train** model (notebook `services/vision/models/wall_quality/code/bd3-train.ipynb`),
kết quả, cách service `vision` dùng lại model, và các giới hạn cần biết khi bảo vệ.
Quyết định kiến trúc và cách phân phối trọng số: [ADR-0012](../04-decisions/0012-wall-condition-vit-classifier.md).

## 1. Bài toán

Phân loại **1 ảnh tường** vào 1 trong 8 lớp:

| Nhãn model | Tên hiện cho thợ | Nguồn ảnh |
|---|---|---|
| `Algae` | Rêu, tảo, nấm mốc | BD3 `algae` |
| `Dampness` | Ẩm, thấm nước | MBDD2025 `leakage` (cắt theo bounding box) |
| `Major_Crack` | Nứt lớn | BD3 `major_crack` |
| `Minor_Crack` | Nứt nhỏ (nứt chân chim) | BD3 `minor_crack` |
| `Normal` | Bình thường | BD3 `plain` / `normal` |
| `Peeling` | Bong tróc sơn | BD3 `peeling` |
| `Spalling` | Bong vỡ lớp vữa, bê tông | BD3 `spalling` |
| `Stain` | Ố bẩn, loang màu | BD3 `stain` |

Thứ tự lớp là thứ tự chữ cái (`ImageFolder` của torchvision), được lưu luôn trong checkpoint (`class_names`).

## 2. Dữ liệu

### 2.1. BD3 (7 lớp)
- Kaggle `praveenkottari/bd3-dataset-for-building-defect-detection`, thư mục `BD3_original_dataset`.
- Chỉ lấy **ảnh gốc**: bỏ mọi thư mục có chữ `aug` (bản augmented sẵn của BD3) để không lọt ảnh gần như trùng
  giữa train và test.
- Gộp tên thư mục lệch nhau bằng bảng `ALIASES` (`plain` → `Normal`, `majorcrack` → `Major_Crack`…).
- **Bỏ ảnh trùng** theo MD5 nội dung file (cùng ảnh nằm ở 2 lớp hoặc 2 thư mục chỉ giữ lần đầu).
- Có chốt an toàn: thiếu lớp nào thì dừng; tổng > 4 500 ảnh thì dừng (dấu hiệu lẫn bản augmented).
- Kết quả: 3 896 ảnh (repo BD3 công bố 3 965 ảnh gốc; phần chênh là ảnh trùng đã bỏ).

### 2.2. MBDD2025 → lớp `Dampness`
BD3 không có lớp ẩm/thấm, nên lấy từ MBDD2025 (ảnh có nhãn bounding box dạng Pascal VOC `.xml`):
1. Quét các file `.xml` theo thứ tự xáo trộn (seed 42) để lấy mẫu đều cả bộ, dừng sớm khi đủ ~700 ảnh nguồn.
2. Chỉ lấy object nhãn `leakage`; bỏ box nhỏ hơn 64 px mỗi cạnh (`MIN_BOX`).
3. Ghép ảnh theo tên file; nếu ảnh thật đã bị resize so với kích thước ghi trong XML thì đổi toạ độ box theo tỉ lệ.
4. Nới box mỗi cạnh 15 % (`PADDING`) để giữ chút ngữ cảnh quanh vết thấm, rồi cắt.
5. Lấy lần lượt **1 box mỗi ảnh**, rồi mới tới box thứ 2, 3 (tối đa 3 box/ảnh, `MAX_CROPS_PER_IMAGE`), để không
   một ảnh UAV nào chiếm nhiều mẫu. Dừng ở 620 crop (`MAX_DAMPNESS`, ngang số ảnh mỗi lớp BD3).
6. Ghi lại **nhóm = ảnh nguồn** của từng crop (bỏ hậu tố augment như `.rf.`, `_flip`) để bước chia tập không
  để 2 crop cùng ảnh rơi vào train và test.

Thống kê lần quét: 1 894 box `leakage`, 178 box quá nhỏ; thu được 620 crop từ 620 ảnh nguồn khác nhau.

### 2.3. Chia tập 60 / 20 / 20 theo nhóm
- Mỗi lớp: xáo các nhóm (seed 42), xếp lần lượt; nhóm rơi vào `train` nếu điểm giữa của nhóm ≤ 60 % số ảnh của
  lớp, `val` nếu ≤ 80 %, còn lại `test`. Ảnh BD3 mỗi ảnh là 1 nhóm; crop MBDD cùng ảnh nguồn luôn chung 1 tập.
- Mỗi ảnh được xoay theo EXIF, đổi RGB, **ép về 512 × 512** (bicubic, không giữ tỉ lệ) rồi lưu JPEG q95.
- Danh sách đầy đủ (tập, lớp, file đã lưu, file gốc): `models/wall_quality/split_manifest.csv`.

| Lớp | train | val | test | tổng |
|---|---:|---:|---:|---:|
| Algae | 371 | 123 | 124 | 618 |
| Dampness | 372 | 124 | 124 | 620 |
| Major_Crack | 347 | 116 | 116 | 579 |
| Minor_Crack | 346 | 116 | 115 | 577 |
| Normal | 353 | 118 | 118 | 589 |
| Peeling | 309 | 103 | 103 | 515 |
| Spalling | 300 | 100 | 100 | 500 |
| Stain | 311 | 103 | 104 | 518 |
| **Tổng** | **2 709** | **903** | **904** | **4 516** |

Các lớp gần cân bằng (500–620 ảnh), nên không dùng trọng số lớp hay oversampling.

## 3. Tiền xử lý và augmentation

| Tập | Biến đổi |
|---|---|
| train | `RandomResizedCrop(224)` (cắt ngẫu nhiên 8–100 % diện tích, tỉ lệ 3/4–4/3) → `RandomHorizontalFlip` → `ToTensor` → `Normalize` ImageNet |
| val, test | `Resize(256)` → `CenterCrop(224)` → `ToTensor` → `Normalize` ImageNet |

Chuẩn hoá ImageNet: mean `[0.485, 0.456, 0.406]`, std `[0.229, 0.224, 0.225]` (lưu trong checkpoint).

Chú ý: vì ảnh đã được ép 512 × 512 ở bước chia tập, chuỗi thật lúc đánh giá là
**ảnh gốc → ép 512 × 512 → Resize 256 → CenterCrop 224**. Code suy luận của vision làm đúng chuỗi này
(`TRAIN_SQUARE = 512` trong `wall_condition.py`). Hàm `predict_image` ở cell 11 của notebook **bỏ bước ép 512**:
với ảnh không vuông nó cắt mất hai bên thay vì bóp ảnh như lúc train, nên không dùng nguyên hàm đó.

## 4. Mô hình

- `torchvision.models.vit_b_16` (Vision Transformer Base, patch 16 × 16, 12 lớp encoder, 768 chiều,
  ảnh vào 224 × 224 → 196 patch + 1 token lớp), khởi tạo từ trọng số `IMAGENET1K_V1`.
- Thay đầu phân loại `heads.head` bằng `Linear(768, 8)`.
- **Fine-tune toàn bộ mạng** (`FEATURE_EXTRACT = False`), 85,8 triệu tham số.

## 5. Huấn luyện

| Tham số | Giá trị |
|---|---|
| Phần cứng | Kaggle GPU T4, AMP (`torch.autocast` + `GradScaler`) |
| Batch | 16 |
| Optimizer | SGD, lr 0,001, momentum 0,9, không weight decay, không lịch giảm lr |
| Loss | `CrossEntropyLoss` |
| Epoch | tối đa 200, **dừng sớm** khi `val_acc` không tăng 15 epoch liền (`PATIENCE`) |
| Chọn model | lưu checkpoint mỗi khi `val_acc` cao hơn mức tốt nhất trước đó |
| Seed | 42 (random, numpy, torch); GPU vẫn có sai khác nhỏ giữa các lần chạy |

Lần chạy dừng sau 53 epoch (epoch 0–52). Train acc lên ~0,98 trong khi val acc dao động 0,91–0,93; val loss
thấp nhất quanh epoch 7–11 rồi tăng dần (`training_history.png`): model bắt đầu overfit, nhưng vì chọn theo
`val_acc` nên checkpoint giữ lại là epoch tốt nhất, không phải epoch cuối.

Checkpoint `best_model.pth` là một `dict`:
`model_state_dict`, `class_names`, `arch = "vit_b_16"`, `mean`, `std`, `val_acc`.

## 6. Kết quả trên tập test (904 ảnh, chưa dùng khi train hay chọn model)

Từ `vt_classification_report.txt` / `vt_confusion_matrix.png` đi kèm checkpoint (`val_acc` = 0,9313):

| Lớp | Precision | Recall | F1 |
|---|---:|---:|---:|
| Algae | 0,961 | 0,992 | 0,976 |
| Dampness | 0,984 | 0,992 | 0,988 |
| Major_Crack | 0,876 | 0,853 | 0,865 |
| Minor_Crack | 0,882 | 0,913 | 0,897 |
| Normal | 0,992 | 0,992 | 0,992 |
| Peeling | 0,918 | 0,874 | 0,896 |
| Spalling | 0,933 | 0,970 | 0,951 |
| Stain | 0,960 | 0,914 | 0,936 |
| **Accuracy** | | | **0,939** |
| Macro avg | 0,938 | 0,937 | 0,938 |

Nhầm lẫn chính: **nứt lớn ↔ nứt nhỏ** (11 + 8 ảnh; ranh giới "lớn/nhỏ" phụ thuộc khoảng cách chụp mà ảnh không
có thang đo), **bong tróc sơn → bong vỡ vữa** (5) và sang nứt lớn (4). `Normal` gần như không nhầm (1 ảnh).

Lưu ý nguồn số: output in trong notebook là của **một lần chạy khác** cùng code (dừng ở epoch 52, val acc tốt nhất
0,9336, test acc 0,9436). Các file kết quả và `best_model.pth` trong repo thuộc cùng một lần chạy
(test acc 0,9392, tính lại từ `vt_results.csv` khớp). Khi báo cáo, dùng số của các file đi kèm checkpoint.

## 7. Dùng trong service vision

- `src/vision/wall_condition.py`, endpoint `POST /wall-condition` (API ở [vision.md](vision.md)), bật bằng
  `WALL_ASSESSOR=vit` (mặc định `mock` cho CI).
- Nạp checkpoint 1 lần, kiểm sha256 (`WALL_MODEL_SHA256`), kiểm `arch` và tên lớp, nạp `strict=True`.
- Tiền xử lý: xoay EXIF → RGB → ép 512 × 512 → Resize 256 → CenterCrop 224 → chuẩn hoá theo checkpoint.
- Ngoài nhãn cả ảnh, ảnh được chia lưới `grid × grid` (mặc định 3 × 3) và phân loại từng ô, vì model train trên
  ảnh cận 1 chỗ lỗi còn thợ thường chụp cả mảng tường. Một ô / cả ảnh được tính là "lỗi gợi ý" khi nhãn khác
  `Normal` và độ tin cậy ≥ 0,6 (`MIN_CONFIDENCE`, giá trị tạm).
- Tốc độ máy dev (CPU, torch 2.15): ~0,3 s/ảnh 224; ảnh + 9 ô ≈ 3 s; lần đầu thêm ~10 s nạp model và kiểm sha256.

## 8. Giới hạn (phải nói khi bảo vệ)

1. **Tập đóng 8 lớp, không có lớp "không phải tường".** Ảnh có giường, đồ đạc, sàn, trần… vẫn bị ép vào 1 trong
   8 lớp, nhiều khi với độ tin cậy rất cao. Thử trên ảnh cả phòng (`room_measure/picture-test/IMG_5040.HEIC`,
   phòng ốp gạch tối, không có lỗi rõ): model báo "Ẩm, thấm nước" 0,89 cho cả ảnh và 0,9999 ở ô có chăn gối.
   Softmax cao **không** có nghĩa là đúng khi ảnh khác xa dữ liệu train.
2. **Khác miền dữ liệu**: BD3 là ảnh chụp cận vùng lỗi do nhóm tác giả BD3 thu thập; MBDD2025 crop từ ảnh UAV.
   Tường trong nhà sơn nước, ốp gạch ở Việt Nam chưa có trong tập test, nên 93,9 % chỉ đúng cho dữ liệu giống BD3.
3. **Lớp `Dampness` khác nguồn** với 7 lớp còn lại: model có thể học "kiểu ảnh MBDD" (góc chụp, độ phân giải)
   thay vì vết thấm. F1 0,988 của lớp này nên được nói kèm cảnh báo đó.
4. Nứt lớn / nứt nhỏ không phân biệt chắc được khi không biết khoảng cách chụp.
5. Chọn model và dừng sớm theo `val_acc` trên cùng tập val; tập test chỉ dùng 1 lần nên số test vẫn khách quan.

Vì vậy mọi kết quả chỉ là **gợi ý**, thợ phải xác nhận (AGENTS.md luật 5), và nên hướng dẫn chụp cận chỗ hư.
Hướng cải thiện: thêm lớp "khác / không phải tường" (ảnh nội thất, sàn, trần), lọc ô bằng mặt tường từ MoGe
(đã có trong pipeline retexture), thu thêm ảnh tường trong nhà ở Việt Nam để test và fine-tune, hiệu chỉnh ngưỡng
(temperature scaling) trên tập val.

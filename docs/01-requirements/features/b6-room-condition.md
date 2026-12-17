# Feature: Tình trạng phòng từ ảnh tường (B6)

- Trạng thái: xong (chưa có màn cho khách, chưa vào PDF)
- Ưu tiên: P3
- Nguồn ý tưởng: Mới (model hung tự train, [wall-condition-model.md](../../03-services/wall-condition-model.md), ADR-0012)

## Vấn đề
Thợ đi khảo sát thấy tường nứt, ẩm, bong tróc… nhưng dự toán không ghi lại hiện trạng, AI dự toán (C5) cũng không
biết để gợi ý công việc sửa. Thợ cần chụp ảnh chỗ hư, có máy gợi ý lỗi, tự chọn lỗi đúng, và lưu thành
"tình trạng phòng" để AI đọc khi dự toán. Không chụp thì không có dữ liệu, mọi thứ chạy như cũ.

## Luồng
1. Màn Dự toán có mục **Tình trạng phòng**, mỗi khu vực 1 thẻ. Chưa có dữ liệu: nút "Thêm ảnh tình trạng".
2. Thợ chọn 1–10 ảnh (ảnh chụp rõ chỗ hư). App tải từng ảnh lên như ảnh khảo sát (`kind = survey`, gắn khu vực),
   rồi gửi danh sách id ảnh để đánh giá.
3. Gateway tạo 1 **lượt** (batch) gồm các ảnh đó, mỗi ảnh 1 bản ghi `processing`; hàng đợi chạy từng ảnh qua vision
   `/wall-condition` (CPU, ~3 s/ảnh). Thẻ ngoài và trang tình trạng hiện **% tiến độ** của lượt = ảnh xong / tổng.
4. Ảnh nào xong thì lỗi của ảnh đó **hiện ngay** trong danh sách (không chờ cả lượt): lỗi mới thêm dòng, lỗi đã có
   thì tăng số ảnh / số vùng, cập nhật % cao nhất. Danh sách xếp theo % cao nhất giảm dần.
5. Mỗi lỗi có ô tick, **mặc định đã tick**. Bấm vào lỗi → màn xem ảnh: vuốt qua các ảnh có lỗi đó, vùng lỗi được
   khoanh khung màu + nhãn + %. Ảnh mới xong có lỗi đó thì tự thêm vào. Bỏ tick ở danh sách hoặc ở màn ảnh.
6. Đã đánh giá xong vẫn **thêm ảnh tiếp** được: ảnh mới gộp vào cùng tình trạng phòng, giữ nguyên tick đã chọn.
   Ảnh sai thì bỏ riêng ảnh đó; ảnh lỗi (vision hỏng) thì thử lại.
7. Thợ bấm **Xác nhận tình trạng** (AGENTS.md luật 5). Từ lúc đó AI dự toán (C5) đọc được các lỗi còn tick của
   khu vực, nhắc hiện trạng và gợi ý công việc sửa có trong catalog; tiền vẫn do estimator tính (luật 4).
   Thêm ảnh mới sau khi xác nhận → phải xác nhận lại (có lỗi chưa ai xem).

## Quy tắc nghiệp vụ
- Chỉ thợ chủ dự án xem và sửa (khách chưa thấy ở bản này).
- Lỗi = nhãn khác "Bình thường" có độ tin cậy ≥ 60 % (ở cả ảnh hoặc 1 ô lưới 3 × 3); vision lọc, gateway gộp.
- Tick lưu theo **loại lỗi** của khu vực (bỏ tick "Ố bẩn" = bỏ ở mọi ảnh). Loại lỗi chưa từng bỏ tick = đang tick.
- Ảnh đã bỏ không tính vào lỗi, tiến độ hay AI; bản ghi giữ lại (có `removedAt`) để truy vết.
- Ảnh phải thuộc dự án, kind `survey`, cùng khu vực (hoặc chưa gắn khu vực). Tối đa 10 ảnh/lần, 40 ảnh/khu vực.
- Đang `processing` quá 15 phút (gateway khởi động lại giữa chừng) → coi như `failed`, thợ bấm thử lại.
- AI chỉ nhận tình trạng **đã xác nhận**, chỉ các lỗi còn tick, dạng có cấu trúc (không gửi ảnh).

## Trạng thái liên quan
`state-machines.md` → Ảnh tình trạng phòng: `processing → done | failed`, `failed → processing` (thử lại).

## API
| Method | Path | Ai gọi | Body | Trả về |
|---|---|---|---|---|
| GET | `/v1/projects/{id}/room-conditions` | Thợ | | `{ items: RoomConditionSummary[] }` (khu vực đã có ảnh) |
| GET | `/v1/projects/{id}/rooms/{roomId}/condition` | Thợ | | `RoomCondition` (tóm tắt + ảnh + ô lưới) |
| POST | `/v1/projects/{id}/rooms/{roomId}/condition/photos` | Thợ | `{ photoIds: string[] }` | 202 `RoomCondition` |
| PATCH | `/v1/projects/{id}/rooms/{roomId}/condition/findings` | Thợ | `{ label, checked }` | `RoomCondition` |
| POST | `/v1/projects/{id}/rooms/{roomId}/condition/confirm` | Thợ | | `RoomCondition` |
| POST | `/v1/room-condition-photos/{id}/retry` | Thợ | | 202 `RoomCondition` |
| POST | `/v1/room-condition-photos/{id}/remove` | Thợ | | `RoomCondition` |

`RoomConditionSummary`: `roomId, roomName, photoCount, progress { batchTotal, batchDone, batchFailed, percent,
running }, findings[{ label, labelVi, checked, photoCount, regionCount, maxConfidence }], confirmedAt?, needsConfirm`.
`RoomCondition` = summary + `photos[{ id, photoId, status, thumbUrl, url, width, height, overall, tiles,
findings, error? }]`.

## Dữ liệu
- `room_conditions` (1 / khu vực): `project_id, room_id UNIQUE, unchecked_labels jsonb, confirmed_at,
  confirmed_by, updated_at`.
- `room_condition_photos`: `project_id, room_id, condition_id, photo_id, batch_id, status, result jsonb
  (kết quả vision đã đổi camelCase), model, error, removed_at, created_by, created_at, finished_at`.
- Migration `0022_room_conditions`.

## Màn hình
- Tab Dự toán: mục "Tình trạng phòng" trên danh sách phương án; mỗi khu vực 1 thẻ: ảnh nhỏ, thanh % khi đang
  phân tích, các chip lỗi màu (đang tick), nhãn "Chưa xác nhận" / "Đã xác nhận".
- Trang Tình trạng phòng: thanh tiến độ, dải ảnh (bấm để bỏ / thử lại), danh sách lỗi có ô tick, nút thêm ảnh,
  nút Xác nhận. Mỗi loại lỗi một màu cố định dùng chung cho chấm, khung, nhãn.
- Màn ảnh theo lỗi: PageView ảnh, khung vùng lỗi + nhãn %, ô "Giữ lỗi này".

## Test cần có
- [x] vision: gộp kết quả, ngưỡng 60 %, API (test_wall_condition.py)
- [x] gateway: thêm ảnh → % tiến độ → lỗi gộp theo khu vực; tick; xác nhận; thêm ảnh sau xác nhận → cần xác nhận lại;
      bỏ ảnh; thử lại; ảnh khác khu vực / khác loại bị từ chối; khách không thấy; AI chỉ nhận lỗi đã xác nhận + còn tick
- [x] assistant: bối cảnh khu vực có `condition`, prompt nhắc hiện trạng
- [x] Flutter: thẻ ngoài hiện %, trang tình trạng hiện lỗi + tick, màn ảnh có khung

## Ngoài phạm vi
- Khách xem tình trạng phòng, đưa vào PDF báo giá / biên bản nghiệm thu (để sau, dữ liệu đã sẵn).
- Lọc vùng không phải tường bằng MoGe, LLM đọc ảnh "xem kỹ".
- Công việc sửa chưa có trong catalog (trám nứt, chống thấm): AI chỉ nhắc, thợ tự thêm dòng.

# ADR-0024: Ảnh phòng thật được AI lát lại bằng Cockpit gpt-image, câu lệnh ảnh do code ghép

- Trạng thái: Đã chốt (2026-12-24). Kế hoạch: `docs/ai-handoff/plans/C5-room-retexture-ai.md`. Thay phần "ảnh minh hoạ tạm" của ADR-0010.

## Bối cảnh
Chat dự toán (C5) chốt xong danh sách vật liệu thì mời "Tạo ảnh minh hoạ", nhưng chỉ ra ảnh giữ chỗ. hung muốn thấy **chính phòng thật** của
dự án được lát vật liệu đã chọn, AI hỏi tuỳ chọn trước khi vẽ (giữ nội thất nào, đổi bề mặt nào), chỉ thợ dùng, ảnh nằm trong chat, không
giới hạn lần vẽ, thấy chưa hợp lý thì gõ yêu cầu chỉnh, và mọi AI phải từ chối việc ngoài phạm vi, chặn cả bằng code.

## Quyết định
- **Nguồn ảnh**: `POST {COCKPIT}/v1/images/edits`, model `gpt-image-2.5`, `size=auto` (giữ tỉ lệ ảnh gốc), ảnh phòng là ảnh 1, ảnh mẫu vật
  liệu riêng của thợ (tối đa 4) là ảnh 2..n. Đo 23/12: ~26 s, giữ đúng nội thất và ánh sáng. Cockpit lỗi → báo lỗi, **không** chuyển DeepSeek
  (không vẽ được). Bridge Codex CLI (`IMAGE_GENERATOR=bridge`, `gpt-image-2`, chỉ 1 ảnh nên bỏ ảnh mẫu) chỉ bật tay.
- **Câu lệnh ảnh do code ghép** từ mẫu có phiên bản (`prompts/room_retexture/edit_prompt.md`, manifest `version`) + tên / mô tả vật liệu lấy
  từ catalog + tuỳ chọn thợ bấm. Ảnh lưu kèm `promptVersion`.
- **Đọc ảnh trước**: model chat (chuỗi Cockpit → DeepSeek) trả JSON strict `{is_room, room_kind, furniture[], visible_surfaces[]}`; ảnh không
  phải phòng → 422. Món giữ / bỏ chỉ nhận đúng tên trong danh sách này.
- **Yêu cầu chỉnh bằng chữ** (hung bổ sung 24/12): bộ lọc phạm vi phòng 2 lớp. Lớp 1 code (`scope_guard.room_edit_allowed`: dài > 300, link,
  chuỗi lách, "vẽ thêm con…"). Lớp 2 model phân loại, `scope` là thuộc tính đầu, viết lại thành `changes[{target, action, object, value ≤ 60}]`.
  Code kiểm lại từng mục (đích / hành động trong danh sách, món có trong ảnh, giá trị qua lớp 1, câu dài không được chép nguyên văn). Chỉ `changes`
  đã kiểm vào câu lệnh ảnh, chữ thợ gõ không bao giờ đi thẳng tới model ảnh. Thợ bấm xác nhận rồi mới vẽ, vẽ trên ảnh vừa tạo gần nhất.
- **Vẽ chạy nền** ở gateway: tin `image` `generating → done | failed`, báo qua socket của thợ, app tự lấy lại hội thoại (và hỏi lại 15 s/lần khi
  còn tin đang vẽ, phòng mất socket). Quá 5 phút coi như `failed`, có Thử lại. Khách xem hội thoại đã chốt chỉ thấy ảnh trước / sau.

## Hệ quả
- Ảnh đẹp, giữ phòng thật mà không cần GPU; đổi lại phụ thuộc lượt của Cockpit (dùng chung tài khoản với Codex, hết lượt thì không vẽ được).
- Có thể lệch nhẹ khung hình hoặc vân vật liệu; ảnh luôn ghi "Ảnh AI minh hoạ, màu / vân thật có thể khác".
- Chưa dùng mask MoGe của C3 để giữ nội thất tuyệt đối: làm sau nếu ảnh lệch nhiều.

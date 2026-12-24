# C8: mục "Thị trường" (tab Vật tư, app Handoff)

> Trạng thái: đã code xong ngày 24/12/2026 (ADR-0022). Khác thiết kế 1 chỗ, hung đồng ý ngày 24/12/2026: gạch, sàn, đá không ghi rõ giá theo viên hay m² thì coi là chưa rõ, không chia ra đ/m². Kế hoạch code: phần [5] của `docs/ai-handoff/plans/C2-norms-tt38-3-cities.md`.
> Hai ý "(đề xuất)": món chưa rõ đơn vị để trống ô giá khi lưu (làm theo); nút "Tìm giá thị trường" ở màn Chọn vật liệu (KHÔNG làm đợt này).

## 1. Vai trò và mục tiêu

Bạn làm tính năng "Thị trường" cho app Handoff (Flutter + gateway Node.js/TypeScript + estimator Python). Thợ gõ tên vật liệu, bấm Tìm, xem giá tham khảo trên mạng, rồi lưu món ưng ý vào "Của tôi" để dùng khi lập dự toán.

Giá Thị trường **chỉ để tham khảo** và **không bao giờ tự vào dự toán**. (đã chốt)

Đọc trước: `AGENTS.md`, `docs/ai-handoff/PROTOCOL.md`, `docs/04-decisions/0002-*` (tiền tính ở estimator), `0014-shop-search-serper.md` (cách đang gọi Serper).

## 2. Luồng chính

1. Thợ vào Vật tư, chọn mục Thị trường, gõ từ khoá, bấm **Tìm**.
2. App gọi gateway. Gateway **luôn gọi Serper Shopping để lấy giá mới**, không dùng lại kết quả cũ. (đã chốt)
3. App hiện danh sách. Mọi bộ lọc và sắp xếp chạy trên kết quả đã có, **không gọi lại Serper**.
4. Thợ bấm "+ Lưu", kiểm lại form điền sẵn rồi lưu vào "Của tôi".

Quy tắc bắt buộc:
- Chỉ tìm khi bấm nút Tìm (hoặc Enter trên bàn phím). **Không tìm theo từng chữ gõ.** Mục Sở XD đang tự tìm sau 350 ms, đừng chép phần đó. (đã chốt)
- Khoá `SERPER_API_KEY` chỉ nằm ở gateway, app không gọi Serper trực tiếp.
- Mỗi lần tìm 40 kết quả tốn 2 lượt, dùng chung với mục Cửa hàng. Ngày 23/12/2026 còn khoảng 2.273 lượt.

## 3. Vị trí trong app

Thứ tự các mục trong tab Vật tư: **Của tôi · Thị trường · Sở XD · Cửa hàng**. (đã chốt)

## 4. Màn 1: lúc mới mở (đã chốt)

```
Vật tư
[ Của tôi | THỊ TRƯỜNG | Sở XD | Cửa hàng ]
[ Tìm vật liệu…                 ] [ Tìm ]
Nhóm phổ biến
[ Gạch ] [ Sơn ]
[ Keo  ] [ Sàn gỗ ]
Tìm gần đây
 tấm nhựa PVC vân đá ốp tường      23/12
 sàn gỗ 12 mm                      23/12
```

- Bấm một dòng "Tìm gần đây": tìm lại từ khoá đó với **giá mới**, tốn 2 lượt như bấm Tìm.
- Chưa tìm lần nào thì ẩn phần "Tìm gần đây".
- Bấm một nhóm: tính như bấm Tìm với từ khoá mặc định của nhóm đó. (đã chốt)

## 5. Màn 2: kết quả (đã chốt)

```
[ tấm nhựa PVC vân đá ốp tường  ] [ Tìm ]
[Nguồn ▾] [Khoảng giá ▾] [Nơi bán ▾] [Giá tăng dần ▾]
36 món                              Xoá lọc
┌ 320.000 – 399.000 đ/tấm   1,22 × 2,44 m ┐
└ Giá tham khảo · cập nhật 23/12          ┘
[ảnh] Tấm nhựa ốp tường vân đá 1220x2440x2.6mm  [+ Lưu]
      320.000 đ  ≈ 107.500 đ/m² · Trí Dũng
[ảnh] Tấm PVC vân đá trắng 1,22x2,44m, 2,6mm    [+ Lưu]
      345.000 đ  ≈ 115.900 đ/m² · Shopee
⚠ Chưa rõ giá theo tấm hay m²
[ảnh] Tấm ốp PVC vân đá VD319                   [+ Lưu]
      105.000 đ  suanhabaochau.com
```

### 5.1 Bộ lọc: tất cả là nút xổ xuống

Bấm nút thì danh sách xổ ngay bên dưới, chọn xong tự đóng, nút hiện thứ vừa chọn. Mỗi lúc chỉ mở một danh sách. Dòng đang chọn có dấu ✓.

| Nút | Nội dung | Cách chạy |
|---|---|---|
| **Nguồn** | Tất cả (tick sẵn), Sàn TMĐT, Tiệm | Dựa vào tên nơi bán Serper trả về. Shopee, Lazada, Tiki, TikTok Shop, Sendo… là Sàn; còn lại là Tiệm. Danh sách sàn để trong file cấu hình |
| **Sàn** (chỉ hiện khi Nguồn = Sàn TMĐT) | Tất cả (tick sẵn), Shopee, Lazada | Nút xổ xuống nằm ngay cạnh nút Nguồn. "Tất cả" gồm mọi sàn, kể cả Tiki, TikTok Shop, Sendo. Đổi Nguồn sang Tất cả hoặc Tiệm thì ẩn nút này và đưa về Tất cả. Lọc trên kết quả đã có, không gọi lại Serper |
| **Khoảng giá** | 2 ô nhập Từ và Đến, nút Xong | So với **giá shop ghi**, không so với giá m². Bỏ trống một ô được. Tự thêm dấu chấm hàng nghìn. Từ lớn hơn Đến thì báo lỗi ngay tại ô |
| **Nơi bán** | Ô tìm tỉnh, rồi: Tất cả (tick sẵn), Đà Nẵng (ghi "nơi của bạn"), 33 tỉnh thành còn lại | **Chỉ làm giao diện, chưa lọc thật.** Xem 5.2 |
| **Sắp xếp** | Giá tăng dần (mặc định), Giá giảm dần | Theo giá shop ghi |

"Xoá lọc" đưa mọi nút về mặc định. Số món là số sau khi lọc. Không còn món nào thì ghi "Không có món nào khớp bộ lọc" kèm nút Xoá lọc.

Khi chọn Nguồn là Sàn TMĐT, hàng nút thành (đã chốt):

```
[Sàn TMĐT ▾] [Sàn: Tất cả ▾] [Khoảng giá ▾] [Nơi bán ▾] [Giá tăng dần ▾]
                 ✓ Tất cả
                   Shopee
                   Lazada
```

### 5.2 Nơi bán

- Thành phố của thợ **tạm đặt cứng là Đà Nẵng**, để ở một hằng số để sau đổi được.
- Chọn tỉnh thì nút đổi chữ và có dấu ✓, nhưng danh sách món **không đổi**. Lý do: Serper Shopping không cho biết tiệm ở tỉnh nào. Không tự thêm logic, không gọi thêm API để đoán. hung xử lý sau.
- Ô tìm tỉnh không phân biệt dấu: gõ "hue" ra Huế, gõ "da nang" ra Đà Nẵng.
- Danh sách 34 tỉnh thành sau sáp nhập: An Giang, Bắc Ninh, Cà Mau, Cao Bằng, Cần Thơ, Đà Nẵng, Đắk Lắk, Điện Biên, Đồng Nai, Đồng Tháp, Gia Lai, Hà Nội, Hà Tĩnh, Hải Phòng, Huế, Hưng Yên, Khánh Hòa, Lai Châu, Lạng Sơn, Lào Cai, Lâm Đồng, Nghệ An, Ninh Bình, Phú Thọ, Quảng Ngãi, Quảng Ninh, Quảng Trị, Sơn La, Tây Ninh, Thái Nguyên, Thanh Hóa, TP. Hồ Chí Minh, Tuyên Quang, Vĩnh Long.

### 5.3 Mỗi món

- Hiện: ảnh nhỏ, tên, giá shop ghi (in đậm), giá m² ước tính nếu tính được, nơi bán, và **một nút "+ Lưu"**.
- Bấm vào món (ngoài nút Lưu) thì mở màn chi tiết.

## 6. Màn 3: chi tiết món (đã chốt)

Ảnh lớn, tên, giá shop ghi, giá m² ước tính, quy cách, nơi bán, nguồn (Sàn hay Tiệm), ngày cập nhật. Hai nút:
- **+ Lưu vào Của tôi**
- **Mở trên Google**: mở trang tìm Google với tên món và nơi bán, vì Serper không trả link trang bán.

## 7. Đọc đơn vị và đổi ra đ/m² (đã chốt: dùng code, không dùng AI)

Serper chỉ trả một con số, không nói là giá một tấm hay một m².

- Đọc kích thước từ tên món: `1220x2440x2.6mm`, `1,22x2,44m`, `60x60` (gạch, hiểu là cm).
- Có đủ dài và rộng thì hiện "≈ … đ/m²". Ví dụ 1,22 × 2,44 = 2,98 m², 320.000 ÷ 2,98 ≈ 107.500 đ/m². Dấu ≈ là bắt buộc vì đây là ước tính.
- Tên đã ghi rõ giá theo m² thì không chia lần nữa.
- Món bán theo thùng, bao, bộ mà tên ghi rõ (sơn 18 L, keo 25 kg, bồn cầu) là **đã rõ đơn vị**: hiện giá shop ghi, không hiện giá m². (đã chốt)
- Không đọc được thì không đoán: xếp vào nhóm "Chưa rõ giá theo tấm hay m²" ở **cuối danh sách**, dù đang sắp xếp kiểu nào, và **không tính vào khoảng giá tham khảo**. Bộ lọc Nguồn và Khoảng giá vẫn áp dụng cho nhóm này.
- Phép tính tiền (giá m², khoảng giá tham khảo) đặt ở estimator theo ADR-0002.

## 8. Khoảng giá tham khảo (đã chốt)

- Chỉ gộp món cùng đơn vị và cùng quy cách.
- Bỏ giá rác (vài shop ghi 1 đ hoặc 175 đ, không tự nhân lên 1.000) và giá lệch quá 4 lần trung vị.
- Mỗi nơi bán tính một giá. Dưới 3 nơi bán thì ẩn khung này.

## 9. Lưu vào Của tôi (đã chốt)

Mở form thêm vật liệu có sẵn, điền trước tên, giá, quy cách, nơi bán, nhóm. Thợ kiểm lại đơn vị và giá rồi mới lưu. Món chưa rõ đơn vị thì để trống giá và nhắc thợ nhập. (vế cuối: đề xuất)

## 10. Không lưu giá để dùng lại (đã chốt)

- Mỗi lần bấm Tìm là một lần tra giá mới. Không có cache, không có nhãn "giá cũ" hay nút Cập nhật.
- Kết quả vừa tìm chỉ giữ trong màn hình, để lọc, sắp xếp, mở chi tiết rồi quay lại mà không gọi Serper lần nữa.
- "Tìm gần đây" chỉ lưu từ khoá và ngày tìm, không lưu giá.
- Ngày trên khung giá là lúc vừa tra.
- Món thợ bấm Lưu thì nằm trong "Của tôi" với giá lúc lưu, không tự đổi theo.

## 11. Các trạng thái khác

| Lúc | Hiện gì |
|---|---|
| Đang tìm | Khung xương danh sách, khoá nút Tìm để không bấm hai lần |
| Không ra món nào | "Không tìm thấy, thử tên khác" kèm nhóm phổ biến |
| Lỗi mạng, hết lượt, thiếu khoá | Câu lỗi dễ hiểu và nút Thử lại; vẫn giữ từ khoá đã gõ |

## 12. Code hiện có liên quan

Đọc ở bản `D:\GraduationProject\DATN\handoff` ngày 24/12/2026. Bản này có thể cũ hơn `main`, nên kiểm lại trước khi sửa.

| File | Đang có gì |
|---|---|
| `apps/mobile/lib/src/features/catalog/presentation/materials_tab.dart` | Tab Vật tư, đang có 3 mục: 0 Của tôi, 1 Sở XD, 2 Cửa hàng. Số 2 viết cứng ở `select()` và `onShops`; chèn Thị trường vào giữa thì phải đổi các số này và `initialTab` ở nơi gọi |
| `apps/mobile/.../catalog/presentation/material_form_dialog.dart` | Form lưu vật liệu. Đã nhận sẵn nơi bán, ghi chú, nhóm; tên, quy cách và giá thì mới điền được từ `catalogItem` (giá Sở XD) hoặc `item`, nên cần thêm tham số |
| `services/gateway/src/shops/serper.ts` | Gọi Serper `/maps` cho mục Cửa hàng, có sẵn cách xử lý lỗi 401, 429, quá 15 giây |
| `services/gateway/src/shops/shop-search.ts` | Mẫu interface nhà cung cấp. **Đừng chép phần cache 24 giờ**, Thị trường luôn lấy giá mới. Làm một interface riêng cho giá thị trường, không nhét vào đây |
| `services/gateway/src/modules/shops/shops.routes.ts` | Mẫu route: chỉ thợ được gọi, giới hạn số lần mỗi phút |

Serper Shopping gọi `POST https://google.serper.dev/shopping`, thân `{ q, gl: "vn", hl: "vi", num: 40 }`, khoá ở header `X-API-KEY`. Trước khi viết bộ đọc, gọi thử 1 lần để xem đúng tên các trường. Test tự động dùng dữ liệu mẫu, không gọi Serper thật.

## 13. Từ khoá

Cách gọi ảnh hưởng nhiều nhất: "Tấm ốp tường giả đá PVC" chỉ ra 7/40 dòng đúng món, "tấm nhựa PVC vân đá ốp tường" ra khoảng 36/40. Mỗi nhóm phổ biến phải dùng từ khoá đã thử tốt, để trong file cấu hình như `data/shop-search/keywords.json`.

## 14. Xong khi

- [ ] Đủ 3 màn đúng hình đã duyệt, chạy tốt ở màn rộng 400 và 1400.
- [ ] Gõ chữ không gọi API; đổi bộ lọc không gọi API; mỗi lần bấm Tìm hoặc "Tìm gần đây" gọi Serper đúng 1 lần.
- [ ] Đọc đúng 3 kiểu kích thước ở mục 7, có test. Món VD319 nằm cuối và không vào khoảng giá.
- [ ] Lọc khoảng giá so với giá shop ghi: nhập 100.000 đến 200.000 thì tấm 320.000 đ bị ẩn.
- [ ] Nút Sàn chỉ hiện khi Nguồn là Sàn TMĐT, mặc định Tất cả; chọn Shopee thì chỉ còn món Shopee; đổi Nguồn thì nút ẩn và về Tất cả.
- [ ] Chọn tỉnh chỉ đổi giao diện.
- [ ] Mục Sở XD, Cửa hàng, Của tôi vẫn chạy như cũ.
- [ ] Không có đường nào đưa giá Thị trường thẳng vào dự toán.

## 15. Không làm lúc này

Lọc tỉnh thật, tra địa chỉ tiệm, dùng AI đọc tên món, so sánh nhiều món, biểu đồ lịch sử giá, cào web, API Shopee. Nút "Tìm giá thị trường" ở màn Chọn vật liệu mới là đề xuất, hỏi hung trước.

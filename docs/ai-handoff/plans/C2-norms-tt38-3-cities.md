# Kế hoạch thống nhất: 668 việc theo Thông tư 38/2026, giá 3 thành phố, tab Sở XD, mục Thị trường

- Mã nghiệp vụ: C2, D2, C1, B1, C8 (Thị trường) · Nhánh: `feature/C2-norms-tt38-3-cities` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md). Codex làm lần lượt phần [1], [2], [3], [5]; mỗi lượt đúng các bước được giao; Claude kiểm, commit rồi mới giao tiếp. Phần [4] Claude làm.
- Codex hết lượt giữa chừng: **Claude tự làm tiếp** phần còn lại (hung chốt 24/12/2026 cho việc này).
- Trạng thái: hung ok và cho bắt đầu ngày 24/12/2026.

## 0. Prompt giao cho Codex (dùng y nguyên, thay `<các bước>`)
> Đọc AGENTS.md, docs/ai-handoff/PROTOCOL.md, rồi làm đúng bước <các bước> của
> docs/ai-handoff/plans/C2-norms-tt38-3-cities.md (phần [5] đọc thêm docs/01-requirements/features/c8-market-prices.md). Không làm ngoài phạm vi. Chỗ nào kế hoạch không ghi hoặc không khớp
> code thì dừng và hỏi. Tiền chỉ tính ở estimator bằng Decimal. Không tự sửa con số trong file dữ liệu. Không commit.
> Xong thì báo: file đã sửa, test đã chạy kèm kết quả, chỗ lệch kế hoạch.

## 1. Điều hung đã chốt (24/12/2026, không bàn lại)
| # | Quyết định |
|---|---|
| Q1 | Giá lấy theo **địa chỉ dự án**: Đà Nẵng, Hà Nội, TP.HCM. Địa chỉ ở tỉnh khác hoặc không nhận ra: **Đà Nẵng**. Thợ đổi được. |
| Q2 | Dự án cũ (đang dùng Hà Nội) **đổi sang Đà Nẵng**. Dự toán, báo giá, hợp đồng, phát sinh đã lưu giữ nguyên số tiền. |
| Q3 | Mở màn chọn việc thấy trước **42 việc hay làm** (mục 8). 668 việc đều tìm được theo tên, mã, nhóm. |
| Q4 | Giá ước tính vẫn tính tiền, có nhãn **"Ước tính"**, thợ sửa được. Trước khi gửi báo giá, app nhắc thợ xem lại. |
| Q5 | Tab Sở XD có nút chọn 3 thành phố, thêm nhóm điện, nước, gỗ, mái… |
| Q6 | Mục **Thị trường**: làm đúng [`c8-market-prices.md`](../../01-requirements/features/c8-market-prices.md). Mỗi lần bấm Tìm là tra giá mới; giá chỉ tham khảo, không tự vào dự toán. |
| Q7 | Thứ tự mục trong tab Vật tư: **Của tôi · Thị trường · Sở XD · Cửa hàng**. |

## 2. Mục tiêu (người dùng thấy gì)
**Tham khảo GitHub:** `datadrivenconstruction/OpenConstructionERP` (đã đánh giá trong thread): học cách tách *định mức* khỏi
*bảng giá theo vùng*, tìm việc bằng từ khoá và nhóm. Không lấy giá và code của họ: giá CWICR không phải giá Việt Nam.

**Thiết kế giao diện**
1. *Dự toán mới*: mỗi khu vực là 1 thẻ, bên trong là các việc đã chọn (tên, khối lượng, tiền tạm tính) và nút **+ Thêm việc**.
   Cuối danh sách có thẻ **Việc chung** (không thuộc phòng nào, không cần số đo).
2. *Chọn việc* (toàn màn hình): ô tìm; hàng chip nhóm (Hay làm · Phá dỡ · Xây · Trát · Ốp · Lát · Láng, chống thấm · Bả, sơn ·
   Trần, vách · Mái · Cửa · Điện · Nước); công tắc **Làm mới | Sửa chữa | Tất cả** (mặc định Tất cả). Mỗi dòng: tên, đơn vị,
   giá tạm tính 1 đơn vị, nhãn "Sửa chữa" nếu là việc sửa, nhãn "Ước tính" màu cam nếu có giá ước tính.
3. Chọn việc theo m2 sàn/tường/trần: khối lượng điền sẵn từ số đo, thợ sửa được (chỉ làm một phần tường). Việc khác: ô nhập
   bắt buộc, đơn vị ghi cạnh ô. Số ≤ 0 hoặc trống: báo lỗi dưới ô, không cho lưu.
4. *Chi tiết việc*: từng vật tư, công, máy: định mức, đơn giá, nguồn, nhãn nguồn (mục 5). Nút sửa giá như hiện có, thêm công và máy.
5. *Tổng quan dự án*: dòng "Giá theo: Đà Nẵng" + nút **Đổi**. Đổi xong hiện "Dự toán làm sau này dùng giá …, dự toán đã lưu không đổi".
6. *Gửi báo giá*: nếu dự toán có giá ước tính, hộp thoại liệt kê các vật tư đó, 2 nút **Xem lại giá** / **Vẫn gửi**.
7. *Vật tư → Sở XD*: 3 chip thành phố trên cùng (mặc định Đà Nẵng, nhớ lần chọn cuối trong phiên), dòng ghi số công bố và tháng,
   phần còn lại như cũ.

Trạng thái phải có: đang tải (skeleton), lỗi + thử lại, tìm không thấy ("Không có việc nào khớp, thử từ khác"). Khách không thấy
nhãn nguồn giá nội bộ (mượn, ước tính), như cảnh báo hiện nay.

## 3. Phạm vi
Được sửa: `services/estimator/{src,migrations,tests}`, `services/gateway/{src,test}`, `services/assistant/{src,tests}` (chỉ lọc danh sách
việc), `data/market-search/`, `apps/mobile/lib/src/features/{estimates,catalog,projects,quotes,change_orders,profile}` + test, `data/catalog/`,
`packages/api-contracts/openapi.yaml`, `docs/`.
Không được sửa: thanh toán, chữ ký, chat, vision, logic import vật liệu của thợ, con số trong `data/catalog/tt38/`.

## 4. Hiện trạng code
| Chỗ | Đang làm gì | Vấn đề |
|---|---|---|
| `catalog.works` (0001) | khoá `(surface, work)`, chỉ floor/wall/ceiling, 8 việc | không chứa được việc điện, nước, phá dỡ |
| `catalog.material_categories.resource_id` | 1 nhóm ↔ 1 tài nguyên | TT38 có nhiều cỡ gạch, mỗi cỡ 1 giá, cùng nhóm "Gạch lát nền" |
| `catalog.prices.basis` | `published` / `provisional` | cần phân biệt mượn, tính ra, ước tính… |
| `Catalog.price_table()` | lấy bảng **mới nhất** của khu vực | admin nạp bảng mới (J1) chỉ có ~21 giá sẽ che mất bảng đủ giá |
| `engine.calculate` | cộng tiền, `other_*_pct`, thiếu giá → 422 | giữ nguyên công thức |
| `estimates.service.ts` | khối lượng luôn lấy từ số đo phòng | việc nhập tay chưa có |
| `projects.service.ts` | `region = body ?? priceRegion ?? 'ha-noi'` | chưa đọc địa chỉ |
| `assistant.service.ts` | gửi hết danh sách việc cho AI | 668 việc sẽ phình prompt |
| `materials_tab.dart` `_PublishedTab` | 271 món, chữ "Hà Nội" viết cứng | thêm thành phố |

## 5. Dữ liệu (Claude chuẩn bị, Codex không sửa số)
Claude đã sinh từ bảng Excel gửi hung (`bang-gia-668-viec-ban-2.xlsx`) và commit trước phần [1]:
- `data/catalog/tt38/works.json`: tài liệu nguồn; `resources[]` (id, tên, loại, đơn vị, nhóm vật liệu, giá từng thành phố
  min/median/max, `basis`, ghi chú nguồn); `norms[]` (mã, tên, đơn vị, trang, dòng định mức, % khác); `works[]` (mã, tên hiện, nhóm,
  `kind` new/repair, `surfaces`, `common_rank`, từ khoá).
- `data/catalog/tt38/expected-totals.json`: tổng tiền trong Excel để đối chiếu; mã trong `factor_100` thì nhân khối lượng 100 rồi mới so.
- `data/catalog/published/{da-nang,ho-chi-minh}-2026-11.json.gz`: 4.460 và 3.243 dòng công bố giá đã đọc từ file Excel của 2 Sở
  (`rows[]`: `row`, `ref`, `grp`, `name`, `unit`, `manufacturer`, `price`). Nguồn hiện cho thợ lấy `ref`, không ghi "tr. <row>".

Quy ước dữ liệu:
- Đơn vị `100m2`, `100m` đổi về `m2`, `m` (chia hệ số cho 100) để thợ khỏi nhầm. File Excel vẫn theo 100.
- Một tên vật tư nhưng khác cỡ/giá thì là 2 tài nguyên khác nhau. 8 việc cũ giữ khoá `(surface, work)` để dự toán và chat AI cũ chạy tiếp.
- `works[].surfaces` rỗng: thợ nhập khối lượng tay (kể cả tường ngoài nhà, vì số đo phòng là mặt trong). Trong API, mỗi surface trả kèm
  `work`: khoá cũ (`tile`, `paint`…) nếu là 1 trong 8 việc cũ, không thì chính mã định mức. Nhờ vậy cùng 1 việc không bị chọn 2 lần.
- Mức thấp/giữa/cao: có từ 3 sản phẩm trở lên thì P10 / trung vị / P90; còn lại 3 mức bằng nhau.
- `basis` → nhãn cho thợ: `published` Sở XD · `borrowed` Mượn giá <thành phố> · `nearest` Cỡ gần nhất · `computed` Tính ra ·
  `reference` Tham khảo tỉnh khác · `estimated` Ước tính.

## 6. Các bước (mỗi bước 1 commit)
### Phần [1] Estimator: nạp dữ liệu và tính tiền
- **[1.1]** Migration `0003_tt38.sql`: nới `prices.basis` (6 giá trị mục 5 + `provisional` cũ); `resources.category_id`;
  `documents.region`; bảng `work_items(norm_code PK, label, grp, kind, unit, surfaces text[], common_rank, search)`.
  Không sửa 0001, 0002.
- **[1.2]** Lệnh `catalog_import.run tt38`: đọc `works.json`, ghi 1 transaction, chạy lại không nhân đôi. Định mức TT38 **thay** 58 mã TT12
  (AK.23000110 → AK.23110, AK.23000210 → AK.23210). Ba bảng giá `da-nang-2026m11`, `ha-noi-2026q3`, `ho-chi-minh-2026m11`.
  Báo lỗi và rollback nếu thiếu giá, thiếu tài nguyên hoặc khác 668 việc.
- **[1.3]** `Catalog.price_table()`: với mỗi tài nguyên lấy giá ở bảng mới nhất **có** tài nguyên đó, để lần nạp J1 không che giá cũ.
  J1 nạp cho 1 thành phố không được đụng giá thành phố khác.
- **[1.4]** Engine: `surface` thêm `other`; hạng mục `other` dùng `work = mã định mức`; mỗi `ResourceLine` thêm `price_basis`;
  gộp cảnh báo: 1 dòng cho mỗi loại nguồn, không phải mỗi vật tư 1 dòng. Kiểm nhóm vật liệu theo `resources.category_id`.
  Khu vực mặc định `da-nang`.
- **[1.5]** `GET /catalog/work-items?region&q&group&kind&common&offset&limit`: tìm không dấu, kèm giá 1 đơn vị (estimator tính, mức giữa)
  và `has_estimated`. `GET /catalog/work-items/{code}`: chi tiết từng vật tư. `/catalog/works` giữ nguyên dạng trả về (8 việc cũ).

### Phần [2] Gateway + app: chọn việc và khu vực giá
- **[2.1]** `regionOf(address)` ở gateway: so không dấu tên tỉnh/thành ở **cuối** địa chỉ (đường "Hà Nội" ở Đà Nẵng không được nhận nhầm);
  nhận "TP.HCM", "Sài Gòn", "Hồ Chí Minh"; không khớp → `da-nang`. Bảng test ít nhất 20 địa chỉ.
- **[2.2]** Migration gateway: `projects.region_source` (`address`/`manual`); dự án `ha-noi` đang có → `da-nang` (Q2). Sửa địa chỉ thì tính lại
  khu vực, trừ khi `manual`. `PATCH` dự án nhận `region`, kiểm có bảng giá. Không đụng bảng dự toán, báo giá, hợp đồng.
- **[2.3]** API dự toán: `roomId` cho phép trống ("Việc chung"); `surface` thêm `other`; `quantity` bắt buộc với `other`, tuỳ chọn với
  bề mặt (có thì dùng, không thì lấy số đo); lưu `quantitySource` = `measured`/`manual`. Phát sinh (F3) dùng được việc mới.
- **[2.4]** Trợ lý AI: chỉ gửi việc hay làm có nhóm vật liệu chọn được (tối đa 60).
- **[2.5]** App: màn chọn việc, thẻ khu vực, việc chung, chi tiết việc, đổi khu vực giá, nhắc trước khi gửi (mục 2.1–2.6).
  Danh sách phân trang 30 dòng, gõ tìm chờ 350 ms.

### Phần [3] Tab Sở XD 3 thành phố
- **[3.1]** Nạp 2 file `published/*.json.gz` vào `published_prices` (dùng `write_documents`), cùng Hà Nội đã có. Thêm nhóm trong
  `catalog.json`: gạch xây, cát, đá, thép, tôn và ngói, gỗ, dây điện, công tắc và ổ cắm, aptomat, đèn, ống luồn, ống và phụ kiện nước,
  chống thấm, keo và vữa khô, kính; còn lại vào "Khác". Nhóm không gắn định mức thì chỉ xem và "Thêm vào Của tôi".
- **[3.2]** Dòng lỗi **không hiện**: thiếu đơn vị, giá ≤ 0, giá thùng ghi đơn vị lít. Dòng lệch > 4 lần trung vị nhóm giữ quy tắc cũ
  (`verified=false` + lý do). In báo cáo số dòng giữ/bỏ mỗi thành phố.
- **[3.3]** `/catalog/materials` thêm `region`; chọn vật liệu trong dự toán lọc theo khu vực giá của dự án. App: 3 chip, chữ nguồn lấy từ
  tài liệu, bỏ chữ "Hà Nội" viết cứng.

### Phần [5] Mục Thị trường (làm sau [3], trước [4])
Yêu cầu đầy đủ ở [`c8-market-prices.md`](../../01-requirements/features/c8-market-prices.md); dưới đây là cách chia code.
- **[5.1]** Estimator `POST /market/analyze`: nhận `[{id, title, price_vnd, seller}]`, trả cho từng món `size`, `sold_by`, `unit_clear`, `price_per_m2`
  (Decimal, làm tròn đồng) và 1 `reference_range` của nhóm cùng đơn vị + quy cách có nhiều nơi bán nhất (≥ 3 nơi bán, bỏ giá rác và lệch > 4 lần).
  Dùng lại `materials.parse_size`. Hàm thuần, test bằng dữ liệu mẫu.
- **[5.2]** Gateway `services/gateway/src/market/`: interface `MarketPriceProvider` riêng + bản Serper (`POST https://google.serper.dev/shopping`,
  `{q, gl:"vn", hl:"vi", num:40}`), **không cache**. Route `POST /v1/market/search` (chỉ thợ, giới hạn lần/phút, dùng POST để app không cache),
  `GET /v1/market/config` (nhóm phổ biến, danh sách sàn, từ khoá, từ `data/market-search/config.json`), `GET /v1/market/recent`.
  Bảng `market_searches(contractor_id, query, searched_at)`: tối đa 10 từ khoá mới nhất mỗi thợ, trùng thì đưa lên đầu, **không lưu giá**.
  Mẫu dữ liệu Serper để viết bộ đọc và test: `services/gateway/test/fixtures/serper-shopping.json` (Claude để sẵn). Không gọi Serper thật trong test.
- **[5.3]** App: feature `apps/mobile/lib/src/features/market/`, 3 màn, bộ lọc chạy trong app trên kết quả đã có. Chèn vào `materials_tab.dart` theo Q7:
  đổi chỉ số viết cứng thành enum, giữ `initialTab` ở nơi gọi chạy đúng. Khung giá tham khảo tính trên toàn bộ kết quả, không đổi theo bộ lọc.
- **[5.4]** `material_form_dialog.dart` nhận dữ liệu điền sẵn; món chưa rõ đơn vị để trống giá. Lưu xong nằm trong Của tôi, `via = market`.

### Phần [4] Kiểm chứng (Claude làm)
- **[4.1]** Script so 668 × 3 = 2.004 tổng: app tính (khối lượng 1, đơn vị gốc) với file Excel. Lệch tối đa 3 đ cho 1 đơn vị (làm tròn từng dòng).
- **[4.2]** Chạy app thật: 1 dự án mỗi thành phố, mỗi dự án có việc theo m2, việc nhập tay, việc có giá ước tính; tạo và gửi báo giá; ảnh chụp.
- **[4.2b]** Thị trường: tìm thật 1 đến 2 lần (2 lượt Serper mỗi lần), kiểm gõ chữ và đổi bộ lọc không gọi API, màn rộng 400 và 1400.
- **[4.3]** `scripts/test-all.ps1`, docs, báo cáo.

## 7. Test bắt buộc
- Estimator: nạp 2 lần ra cùng số dòng; thiếu 1 giá → rollback; giá mới chỉ có vài tài nguyên không che giá cũ; `other` thiếu mã → 422;
  tổng của ít nhất 20 việc × 3 thành phố khớp số trong file; tìm "op tuong", "aptomat", "AK.51280".
- Gateway: bảng địa chỉ; dự án cũ đổi khu vực nhưng dự toán và báo giá cũ y nguyên; sửa địa chỉ với `address` và `manual`;
  việc chung không cần số đo; việc `other` thiếu số lượng → 400; tổng vẫn chỉ do estimator tính. Chạy `pnpm test:pg`.
- Thị trường: đủ các ý ở mục 14 của `c8-market-prices.md`.
- App: tìm, lọc nhóm, chọn, nhập số sai, nhắc giá ước tính, đổi thành phố ở tab Sở XD.

## 8. 42 việc hay làm (thứ tự hiện)
Tháo dỡ: SA.11332 phá tường gạch · SA.11213 phá nền gạch · SA.21272 tháo gạch ốp · SA.11611 phá vữa trát · SA.11821 cạo sơn · SA.21313 tháo bệ xí
Xây, trát: AE.63110 · AE.73110 · AK.21120 trát ngoài · AK.21220 trát trong · SB.61220 trát trong (sửa) · AK.41110 láng nền · AK.92111 chống thấm
Lát, ốp: AK.51240 · AK.51260 · AK.51280 · AK.51290 · AK.31140 · AK.31150 · AK.31160 · AK.31230 ốp chân tường · AK.56220 đá cầu thang
Bả, sơn: AK.82510 · AK.82520 · AK.84112 · AK.84114 · AK.84222 · AK.84224
Trần, vách, mái: AK.66110 · AK.66210 · AK.77421 · AK.12222 mái tôn
Điện: BA.16103 dây · BA.14402 ống luồn · BA.17101 công tắc · BA.17202 ổ cắm · BA.18202 aptomat · BA.13605 đèn âm trần
Nước: BB.42021 ống PPR · BB.91101 chậu rửa · BB.91201 bồn cầu · BB.91401 sen tắm

## 9. Docs
ADR mới: định mức TT38 + giá theo thành phố + nhãn nguồn giá; ADR mới: giá thị trường qua Serper Shopping, không cache. Cập nhật `business-table.md` (B1, C1, C2, D2), `estimator.md`, `gateway.md`,
`mobile.md`, `data/README.md`, `openapi.yaml`.

## 10. Tiêu chí xong
- [ ] 668 việc tìm được, chọn được, tính được ở cả 3 thành phố, không việc nào thiếu giá.
- [ ] 2.004 tổng khớp file Excel theo mục [4.1].
- [ ] Dự án Đà Nẵng, Hà Nội, TP.HCM mới tự lấy đúng giá; dự án cũ dùng Đà Nẵng; báo giá cũ không đổi 1 đồng.
- [ ] Giá ước tính luôn có nhãn ở phía thợ và được nhắc trước khi gửi.
- [ ] Tab Sở XD đổi được 3 thành phố, có báo cáo số dòng giữ/bỏ.
- [ ] Mục Thị trường đạt danh sách kiểm ở mục 14 của `c8-market-prices.md`; không có đường nào đưa giá Thị trường thẳng vào dự toán.
- [ ] test-all xanh, có ảnh chạy thật.

## 11. Ngoài phạm vi
Lọc tỉnh thật ở Thị trường, nút "Tìm giá thị trường" ở màn Chọn vật liệu · thợ tự tạo công thức việc mới · tự cập nhật giá hằng tháng · tỉnh thứ 4.

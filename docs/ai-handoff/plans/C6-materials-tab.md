# Kế hoạch: Tab "Vật tư" trong app chính (kho vật liệu + Sở XD + Cửa hàng), lịch sử giá

- Mã nghiệp vụ: C6 (số 12–13) + C7 · Nhánh: `feature/C6-materials-tab` · Người review: AI kiến trúc (thread dự án)
- Làm theo [`../PROTOCOL.md`](../PROTOCOL.md). hung chốt 18/12/2026: gộp tab Cửa hàng thành tab Vật tư, giá cũ = quá
  90 ngày, có lịch sử giá.

## 1. Mục tiêu (người dùng thấy gì)
Thợ (vai contractor) thấy thanh dưới: **Dự án · Báo giá · Khách hàng · Vật tư** (tab "Cửa hàng" cũ thành "Vật tư").
1. Tab **Vật tư** có 3 mục chuyển ở trên cùng (`SegmentedButton` hoặc `TabBar`): **Của tôi** (mặc định) · **Sở XD** · **Cửa hàng**.
   - **Của tôi**: ô tìm, chip lọc theo nhóm (có số lượng), chip **"⚠ Giá cũ (n)"** (giá quá 90 ngày). Mỗi dòng: ảnh, tên,
     hãng · nhà cung cấp, giá `đ/đơn vị nhóm`, dòng nhỏ nguồn giá + ngày (vàng "giá cũ > 90 ngày" khi quá hạn).
     Chạm dòng → **màn chi tiết vật liệu**. Nút nổi **"+ Thêm"** mở menu 4 mục: Thêm tay · Nhập file theo mẫu ·
     Nhập báo giá qua AI · Thêm từ cửa hàng (chuyển sang mục Cửa hàng).
   - **Sở XD**: tra công bố giá như tab "Sở Xây dựng" của `/dev/materials` hiện nay, thêm nút **"Thêm vào Của tôi"**
     trên từng sản phẩm (mở form thêm điền sẵn tên, hãng, quy cách, nhóm, giá; lưu với nguồn giá = Sở XD).
   - **Cửa hàng**: đúng màn `ShopsScreen` (C7) hiện nay, không đổi.
2. **Màn chi tiết vật liệu**: thông tin + ảnh, nút Sửa / Xoá / Đổi ảnh; khối **Lịch sử giá** (mỗi lần giá đổi: ngày, giá,
   nguồn, cách nhập; giá mới nhất trên cùng; ≥ 2 mốc thì có mũi tên tăng / giảm %); khối **Đang dùng trong dự toán**
   (tên dự án · tên dự toán, chạm mở dự án); nút "Tìm cửa hàng" khi có nhà cung cấp trùng tên cửa hàng đã lưu (nếu
   không làm được đơn giản thì bỏ, ghi trong báo cáo).
3. **Màn chọn vật liệu khi lập dự toán** (`pickMaterial`): mục "Vật liệu của tôi" vẫn xếp trên, thêm nhãn giá cũ; cuối
   danh sách thêm 2 nút **"+ Thêm vật liệu mới"** (form thêm, chọn sẵn nhóm đang chọn; lưu xong **chọn luôn** vật liệu
   đó và đóng màn) và **"Tìm cửa hàng gần"** (mở `ShopsScreen` dạng trang con).
4. Bỏ lối vào cũ: route `/dev/materials` chuyển (redirect) sang tab Vật tư; nút "Vật liệu của tôi…" trong Hồ sơ bỏ;
   `MyMaterialsScreen` và `MaterialsManagerScreen` không còn ai dùng thì xoá (giữ `MaterialFormDialog`, chuyển file).

Khách (vai client) không thấy gì thay đổi.

## 2. Phạm vi
Được sửa / thêm:
- Gateway: `src/modules/catalog/*`, `src/modules/material-imports/material-imports.service.ts` (chỉ chỗ ghi lịch sử giá),
  `src/store/{types.ts,store.ts,memory-store.ts}`, `src/store/pg/{migrations.ts,pg-store.ts}`, test `test/catalog*.test.ts`,
  `test/material-imports.test.ts` (hoặc file test mới `test/material-history.test.ts`).
- Flutter: `apps/mobile/lib/src/features/catalog/**`, `features/home/presentation/home_screen.dart`,
  `features/profile/profile_screen.dart` (bỏ nút), `core/router/app_router.dart` (redirect), test trong `apps/mobile/test/`.
- Docs + openapi ở mục 6.

Không được sửa: `features/shops/**` (chỉ được **import** `ShopsScreen` để nhúng), estimator, assistant (AI ưu tiên vật
liệu của tôi là kế hoạch sau), logic import (C6) ngoài 1 lời gọi ghi lịch sử giá.

## 3. Hiện trạng code
| File | Đang làm gì |
|---|---|
| `apps/mobile/lib/src/features/home/presentation/home_screen.dart` | Thợ: 4 tab `Dự án, Báo giá, Khách hàng, Cửa hàng` (`ShopsScreen` chỉ dựng khi mở tab lần đầu: `_opened`). `IndexedStack`. |
| `apps/mobile/lib/src/features/catalog/presentation/materials_manager_screen.dart` | Trang thử `/dev/materials`: `_PublishedTab` (Sở XD, tìm + lọc nhóm, chỉ xem), `_MineTab` (của tôi + nút Import → `import/import_choice_sheet.dart`), `_MyMaterialTile`, `_Pill`. **Đem các phần này sang tab Vật tư**, không viết lại từ đầu. |
| `apps/mobile/lib/src/features/catalog/presentation/my_materials_screen.dart` | `MyMaterialsScreen` (màn cũ, mở từ Hồ sơ) + `MaterialFormDialog` (form thêm / sửa dùng chung, có `initialSupplier`, `initialNote`, `initialCategoryId`, `savedShops`). |
| `apps/mobile/lib/src/features/catalog/presentation/material_picker_screen.dart` | `pickMaterial(...)` + `MaterialPickerScreen` (mục "Vật liệu của tôi" rồi "Công bố giá Sở Xây dựng", `MaterialCard`). Dùng ở `estimates/presentation/estimate_builder_screen.dart` và `assistant/presentation/proposal_editor_screen.dart`. |
| `apps/mobile/lib/src/features/catalog/domain/material.dart` | `MaterialItem` (có `quotedAt`, `priceSource`, `importedVia`, `supplier`…), `MaterialCategory`. |
| `apps/mobile/lib/src/features/catalog/data/catalog_repository.dart` | `mine()`, `saveMine(...)`, `deleteMine`, `uploadPhoto`, `search`, `detail`, import… |
| `apps/mobile/lib/src/features/profile/profile_screen.dart` dòng ~229 | Nút "Vật liệu của tôi (giá thợ nhập) · xem công bố giá" → `MyMaterialsScreen`. |
| `apps/mobile/lib/src/core/router/app_router.dart` | Route `/dev/materials` → `MaterialsManagerScreen`. |
| `services/gateway/src/modules/catalog/catalog.routes.ts` | `GET/POST /v1/me/materials`, `PATCH/DELETE /v1/me/materials/:id`, `POST …/:id/photo`. |
| `services/gateway/src/modules/catalog/catalog.service.ts` | `listMine`, `create` (dòng ~122, `priceSource: 'manual'`), `update` (dòng ~130: đổi giá → đặt lại nguồn giá), ảnh. |
| `services/gateway/src/modules/material-imports/material-imports.service.ts` `commit` (dòng ~175–190) | Nhập: trùng khoá → `contractorMaterials.update`, không thì `create`. |
| `services/gateway/src/store/types.ts` `ContractorMaterial` | Thuộc tính vật liệu (giá `unitPriceVnd`, `priceSource`, `priceRef`, `quotedAt`, `source`, `importBatchId`…). `Estimate.items[].materials` = `{ materialId } \| { contractorMaterialId }`. |
| `services/gateway/src/store/pg/migrations.ts` | Migration mới nhất `0024_saved_shop_hours`. |

## 4. Các bước (mỗi bước 1 commit)

### [1] Gateway: bảng lịch sử giá + ghi ở mọi chỗ đổi giá
- Kiểu mới `MaterialPriceEntry` (`types.ts`): `id, contractorId, materialId, unitPriceVnd, priceSource, priceRef?, quotedAt?,
  supplier?, via: 'manual' | 'template' | 'ai' | 'catalog', importBatchId?, createdAt`.
- Store: `materialPriceHistory: { create(...), listByMaterial(materialId) }` ở `store.ts`, `memory-store.ts`, `pg-store.ts`.
- Migration `0025_material_price_history`: bảng `material_price_history` (`material_id` FK `contractor_materials(id)` ON DELETE
  CASCADE, `unit_price_vnd bigint NOT NULL CHECK > 0`, `price_source text NOT NULL`, index `(material_id, created_at)`);
  **cùng migration** chèn 1 mốc cho mỗi vật liệu đang có (giá hiện tại, `created_at = coalesce(updated_at, created_at)`,
  `via = coalesce(source, 'manual')`).
- 1 hàm duy nhất `recordPrice(store, material, via)` (đặt trong `catalog.service.ts`, export) gọi ở: tạo tay, sửa khi giá
  đổi, nhập file (tạo mới và cập nhật **khi giá đổi**), thêm từ Sở XD (bước [2]). Không đổi giá thì không ghi.
  Nhập file chạy trong `store.transaction` → ghi lịch sử bằng store của transaction.
- Test: tạo → 1 mốc; sửa tên không đổi giá → vẫn 1; sửa giá → 2; nhập T01 rồi T08 (`data/samples/material-import/`) → mỗi
  vật liệu 2 mốc `via = template`; xoá vật liệu → mất lịch sử (cascade, chạy cả `pnpm test:pg`).

### [2] Gateway: chi tiết vật liệu + thêm từ Sở XD
- `GET /v1/me/materials/:id` → `{ material (như listMine), priceHistory: [{unitPriceVnd, priceSource, quotedAt, supplier,
  via, createdAt}] (mới trước), usedIn: [{projectId, projectName, estimateId, estimateName, createdAt}] }`.
  `usedIn`: duyệt dự toán của các dự án thợ sở hữu, dự toán có `items[].materials[*].contractorMaterialId === id`.
  Vật liệu của người khác → 404.
- `POST /v1/me/materials` nhận thêm `fromCatalogId?: string`: có thì gateway tra sản phẩm Sở XD (qua `catalog.service`
  sẵn có, đúng khu vực giá mặc định của thợ), **lấy giá công bố từ server** (không tin giá app gửi), đặt
  `priceSource: 'catalog'`, `priceRef: <id>`, `via: 'catalog'`. Sản phẩm không có → 404; khác nhóm → 400.
- Test cho cả hai.

### [3] Flutter: tab Vật tư (Của tôi · Sở XD · Cửa hàng)
- Màn mới `features/catalog/presentation/materials_tab.dart` `MaterialsTab` (3 mục). Dời `_PublishedTab`, `_MineTab`,
  `_MyMaterialTile`, `_Pill` từ `materials_manager_screen.dart` sang (hoặc file con trong `presentation/materials_tab/`).
  Mục Cửa hàng nhúng `ShopsScreen` **chỉ dựng khi mở lần đầu** (giữ cách `_opened` của `home_screen.dart`: tốn lượt Serper
  + xin quyền vị trí).
- `home_screen.dart`: thợ đổi tab thứ 4 thành `(Icons.inventory_2_outlined, 'Vật tư', MaterialsTab(...))`. Tab Vật tư mở lần
  đầu mới dựng (như hiện tại).
- Của tôi: chip nhóm có số lượng, chip "⚠ Giá cũ (n)"; dòng giá cũ chữ vàng. Hằng `kStalePriceDays = 90` + hàm
  `isStalePrice(MaterialItem, {DateTime? now})` trong `domain/material.dart` (ngày tính: `quotedAt` nếu có, không thì
  ngày cập nhật / tạo; cần thì thêm `updatedAt` vào `MaterialItem.fromJson`).
- Nút "+ Thêm" → menu 4 mục: Thêm tay (`MaterialFormDialog`), Nhập file theo mẫu / qua AI (luồng `import_choice_sheet`
  sẵn có), Thêm từ cửa hàng (chuyển sang mục Cửa hàng).
- Sở XD: nút "Thêm vào Của tôi" → `MaterialFormDialog` điền sẵn + gọi `saveMine(..., fromCatalogId: id)` (thêm tham số
  vào repository). Thêm xong toast + mục Của tôi tải lại.
- Test widget: tab Vật tư có 3 mục; lọc "Giá cũ" ra đúng dòng (dùng `now` cố định); menu "+ Thêm" đủ 4 mục; "Thêm vào
  Của tôi" gửi `fromCatalogId`.

### [4] Flutter: màn chi tiết vật liệu
- `features/catalog/presentation/material_detail_screen.dart` `MaterialDetailScreen(id)`: gọi `GET /v1/me/materials/:id`
  (thêm `materialDetail(id)` vào repository + model `MaterialDetail`, `PriceEntry`, `MaterialUsage` trong domain).
- Khối thông tin (ảnh lớn, các thuộc tính có giá trị, nhãn nguồn giá), nút Sửa (`MaterialFormDialog`) / Xoá (hỏi xác nhận)
  / Đổi ảnh (như `_MineTab` đang làm).
- Lịch sử giá: danh sách mốc (ngày · giá · nguồn · cách nhập), mốc mới nhất đậm; so mốc liền trước hiện ▲ / ▼ %.
  1 mốc thì chỉ hiện 1 dòng, không có %.
- Đang dùng trong dự toán: danh sách, chạm → `context.go('/projects/<id>')` (route sẵn có). Rỗng thì ghi "Chưa dùng".
- Test widget: 3 mốc giá hiện đúng thứ tự + % ; usedIn rỗng / có.

### [5] Flutter: màn chọn vật liệu khi lập dự toán
- `material_picker_screen.dart`: dòng Của tôi có nhãn giá cũ; cuối danh sách 2 nút "+ Thêm vật liệu mới" và
  "Tìm cửa hàng gần".
  - Thêm mới: `MaterialFormDialog` với `initialCategoryId` = nhóm đang lọc (từ `resourceId`); lưu xong `Navigator.pop`
    trả **vật liệu vừa tạo** (chế độ chọn) để dự toán dùng luôn.
  - Tìm cửa hàng: `Navigator.push(ShopsScreen(...))` trang con; quay về thì tải lại "Của tôi" (có thể vừa thêm từ cửa hàng).
- Test widget: thêm mới trong màn chọn → `pickMaterial` trả về vật liệu mới.

### [6] Dọn lối vào cũ + docs
- `app_router.dart`: `/dev/materials` → redirect về `/` và mở tab Vật tư (cách đơn giản: `HomeScreen` nhận
  `initialTab`; hoặc query `/?tab=materials`). Bỏ nút trong `profile_screen.dart`. Xoá `MaterialsManagerScreen`,
  `MyMaterialsScreen` nếu không còn chỗ dùng; dời `MaterialFormDialog` sang `presentation/material_form_dialog.dart`
  (cập nhật import ở `shops/` **chỉ đường import**, không sửa logic shops). Sửa test cũ trỏ tới màn đã xoá cho khớp.
- Docs: `docs/01-requirements/features/c1-material-import.md` (mục Màn hình: tab Vật tư thay `/dev/materials`; thêm
  chi tiết + lịch sử giá), `docs/03-services/mobile.md` (feature catalog), `docs/03-services/gateway.md` (catalog: chi tiết,
  lịch sử giá, `fromCatalogId`), `docs/02-architecture/data-model.md` (bảng `material_price_history`),
  `packages/api-contracts/openapi.yaml` (`GET /v1/me/materials/{id}`, `fromCatalogId`), `docs/01-requirements/business-table.md`
  (dòng C6/C7 ghi "tab Vật tư").

## 5. Test bắt buộc
Như từng bước. Cuối: `scripts/test-all.ps1` xanh (có `gateway (postgres)`), `flutter analyze`, `pnpm typecheck` sạch.
Chạy app (`flutter run -d web-server`) đăng nhập thợ, chụp màn hình tab Vật tư (3 mục), chi tiết vật liệu có ≥ 2 mốc giá
(nhập T01 rồi T08), màn chọn vật liệu có 2 nút mới → đính kèm đường dẫn ảnh trong báo cáo.

## 6. Docs
Như bước [6].

## 7. Tiêu chí xong
- [ ] Thợ thấy tab "Vật tư" (3 mục), không còn tab "Cửa hàng" riêng; khách không đổi.
- [ ] Lọc giá cũ 90 ngày đúng; menu "+ Thêm" đủ 4 cách.
- [ ] Sở XD → "Thêm vào Của tôi": giá lấy từ server, nguồn giá Sở XD.
- [ ] Lịch sử giá ghi ở mọi chỗ đổi giá (tay, file, Sở XD); migration có mốc đầu cho dữ liệu cũ; xoá vật liệu xoá lịch sử.
- [ ] Chi tiết vật liệu: lịch sử giá + dự toán đang dùng.
- [ ] Màn chọn vật liệu: thêm mới là chọn luôn; mở được cửa hàng.
- [ ] `/dev/materials` không còn màn riêng; Hồ sơ không còn nút cũ.
- [ ] test-all xanh; ảnh chụp màn hình trong báo cáo.

## 8. Ngoài phạm vi
- AI dự toán (C5) ưu tiên / gợi ý vật liệu "Của tôi": kế hoạch riêng (cần đổi assistant + catalog shortlist).
- Biểu đồ giá, so giá giữa nhà cung cấp, cảnh báo giá cũ trong dự toán / báo giá.
- Khách xem kho vật liệu của thợ.

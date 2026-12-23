import { z } from 'zod';
import { DEFAULT_REGION } from '../../shared/region.js';

const Bool = z.enum(['true', 'false']).transform((v) => v === 'true');

/** GET /v1/catalog/materials: lọc như estimator + phân trang theo trang (1, 2, …). */
export const MaterialQuery = z.object({
  region: z.string().default(DEFAULT_REGION),
  category: z.string().optional(),
  q: z.string().trim().max(100).optional(),
  brand: z.string().optional(),
  size: z.string().optional(),
  min: z.coerce.number().int().nonnegative().optional(),
  max: z.coerce.number().int().nonnegative().optional(),
  resourceId: z.string().optional(),
  selectable: Bool.optional(),
  page: z.coerce.number().int().min(1).default(1),
  pageSize: z.coerce.number().int().min(1).max(50).default(20),
});
export type MaterialQuery = z.infer<typeof MaterialQuery>;

export const MATERIAL_UNITS = [
  'm', 'm2', 'm3', 'kg', 'tấn', 'lít', 'cái', 'bộ', 'viên', 'bao', 'thùng', 'lon', 'can', 'cuộn', 'cây', 'tấm', 'hộp',
  'bóng', 'ống', 'thanh', 'cặp', 'tủ', 'cột', 'bịch', 'tuýp',
] as const;

/** Vật liệu thợ tự nhập. Đơn vị lấy theo nhóm (server), trừ nhóm giữ đơn vị công bố. */
export const ContractorMaterialBody = z.object({
  categoryId: z.string().min(1),
  name: z.string().trim().min(1).max(200),
  brand: z.string().trim().max(120).optional(),
  spec: z.string().trim().max(200).optional(),
  unitPriceVnd: z.number().int().positive().max(1_000_000_000),
  note: z.string().trim().max(300).optional(),
  // Số 12: thuộc tính thêm, trống = không có.
  code: z.string().trim().max(60).optional(),
  color: z.string().trim().max(60).optional(),
  origin: z.string().trim().max(60).optional(),
  supplier: z.string().trim().max(120).optional(),
  quotedAt: z.iso.date().optional(),
  /** C1 [3.1]: chỉ dùng với nhóm keepUnit (dây điện, ống nước…); nhóm khác lấy đơn vị của nhóm. */
  unit: z.enum(MATERIAL_UNITS).optional(),
});
export type ContractorMaterialBody = z.infer<typeof ContractorMaterialBody>;
export const ContractorMaterialPatch = ContractorMaterialBody.partial();

/** C6 [2]: tạo vật liệu; `fromCatalogId` = chép từ công bố giá Sở XD (giá lấy ở server, không tin giá app gửi). */
export const ContractorMaterialCreate = ContractorMaterialBody.extend({
  fromCatalogId: z.string().min(1).max(120).optional(),
  /** C8 [5.4]: lưu từ Thị trường (thợ đã kiểm lại giá và đơn vị trong form). Chỉ để ghi nguồn. */
  via: z.literal('market').optional(),
});
export type ContractorMaterialCreate = z.infer<typeof ContractorMaterialCreate>;

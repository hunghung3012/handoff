import { z } from 'zod';

const Vnd = z.number().int().nonnegative();

export const PriceOverrideBody = z
  .object({ min: Vnd, median: Vnd, max: Vnd, reason: z.string().trim().min(1, 'Ghi đè giá phải có lý do') })
  .refine((p) => p.min <= p.median && p.median <= p.max, 'Cần min ≤ median ≤ max');

/** C1: vật liệu chọn cho 1 tài nguyên: sản phẩm catalog hoặc vật liệu thợ tự nhập (giá lấy từ DB, không từ app). */
export const MaterialRefBody = z.union([
  z.object({ materialId: z.string().min(1) }).strict(),
  z.object({ contractorMaterialId: z.string().min(1) }).strict(),
]);

const OptionName = z.string().trim().min(1).max(60);

/** D2 [2.3]: kiểm dạng thập phân bằng chuỗi, giữ nguyên độ chính xác gửi estimator. */
const Quantity = z.union([z.string(), z.number()])
  .transform((v) => String(v).trim().replace(',', '.').replace(/^0+(?=\d)/, ''))
  .refine((s) => /^(?:\d{1,6}(?:\.\d{1,3})?|1000000(?:\.0{1,3})?)$/.test(s) && /[1-9]/.test(s),
    'Khối lượng phải dương, tối đa 1.000.000 và không quá 3 chữ số lẻ');

/** C2 [2.3]: chỉ nhận các bộ lọc công khai, vùng giá lấy từ dự án. */
export const WorkItemsQuery = z.object({
  q: z.string().trim().max(100).optional(),
  group: z.string().trim().optional(),
  kind: z.enum(['new', 'repair']).optional(),
  common: z.enum(['true', 'false']).optional(),
  offset: z.coerce.number().int().nonnegative().optional(),
  limit: z.coerce.number().int().min(1).max(100).optional(),
});
export const WorkCode = z.string().regex(/^[a-zA-Z0-9][a-zA-Z0-9.-]*$/);

export const CreateEstimateBody = z.object({
  /** C4: tên phương án. */
  name: OptionName.optional(),
  items: z
    .array(
      z.object({
        roomId: z.string().trim().min(1).optional(),
        surface: z.enum(['floor', 'wall', 'ceiling', 'other']),
        work: z.string().trim().min(1),
        quantity: Quantity.optional(),
        priceOverrides: z.record(z.string(), PriceOverrideBody).default({}),
        /** tài nguyên định mức (vd. tile_floor) → vật liệu đã chọn. */
        materials: z.record(z.string(), MaterialRefBody).default({}),
      }).refine((it) => it.quantity !== undefined || (it.roomId && it.surface !== 'other'),
        { message: 'Việc chung hoặc việc nhập tay cần khối lượng', path: ['quantity'] }),
    )
    .min(1),
  markup: z
    .object({
      overheadPct: z.number().min(0).max(100).default(10),
      profitPct: z.number().min(0).max(100).default(8),
      vatPct: z.number().min(0).max(100).default(10),
    })
    .default({ overheadPct: 10, profitPct: 8, vatPct: 10 }),
});

export type CreateEstimateBody = z.infer<typeof CreateEstimateBody>;

export const RenameEstimateBody = z.object({ name: OptionName });

/** C4: so 2–4 dự toán (phương án) ở cùng mức giá. */
export const CompareEstimatesBody = z.object({
  estimateIds: z.array(z.string().min(1)).min(2).max(4),
  tier: z.enum(['min', 'median', 'max']).default('median'),
});

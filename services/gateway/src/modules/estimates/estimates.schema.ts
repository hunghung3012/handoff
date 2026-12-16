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

export const CreateEstimateBody = z.object({
  /** C4: tên phương án. */
  name: OptionName.optional(),
  items: z
    .array(
      z.object({
        roomId: z.string().min(1),
        surface: z.enum(['floor', 'wall', 'ceiling']),
        work: z.string().min(1),
        priceOverrides: z.record(z.string(), PriceOverrideBody).default({}),
        /** tài nguyên định mức (vd. tile_floor) → vật liệu đã chọn. */
        materials: z.record(z.string(), MaterialRefBody).default({}),
      }),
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

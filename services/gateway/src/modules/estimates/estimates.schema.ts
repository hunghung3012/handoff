import { z } from 'zod';

const Vnd = z.number().int().nonnegative();

export const PriceOverrideBody = z
  .object({ min: Vnd, median: Vnd, max: Vnd, reason: z.string().trim().min(1, 'Ghi đè giá phải có lý do') })
  .refine((p) => p.min <= p.median && p.median <= p.max, 'Cần min ≤ median ≤ max');

export const CreateEstimateBody = z.object({
  items: z
    .array(
      z.object({
        roomId: z.string().min(1),
        surface: z.enum(['floor', 'wall', 'ceiling']),
        work: z.string().min(1),
        priceOverrides: z.record(z.string(), PriceOverrideBody).default({}),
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

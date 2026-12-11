import { z } from 'zod';
import type { QuoteTerms } from '../../store/types.js';

const Trigger = z.discriminatedUnion('type', [
  z.object({ type: z.literal('signing') }),
  z.object({ type: z.literal('progress'), percent: z.number().min(1).max(100) }),
  z.object({ type: z.literal('status'), status: z.enum(['acceptance', 'warranty', 'closed']) }),
]);

export const PaymentPlan = z
  .array(
    z.object({
      name: z.string().trim().min(1).max(80),
      percent: z.number().positive().max(100),
      trigger: Trigger,
      retention: z.boolean().optional(),
    }),
  )
  .min(1)
  .max(10)
  // So sánh tỉ lệ (không phải tiền); chia tiền theo % do estimator làm.
  .refine((p) => Math.abs(p.reduce((s, x) => s + x.percent, 0) - 100) < 1e-9, 'Tổng % các đợt phải bằng 100');

export const Terms = z.object({
  paymentPlan: PaymentPlan,
  warrantyMonths: z.number().int().min(0).max(120),
  validDays: z.number().int().min(1).max(180),
  exclusions: z.string().max(2000),
  notes: z.string().max(2000),
});

/** Mặc định 30/40/25 + giữ 5% bảo hành (đã chốt với hung). */
export const DEFAULT_TERMS: QuoteTerms = {
  paymentPlan: [
    { name: 'Đặt cọc khi ký', percent: 30, trigger: { type: 'signing' } },
    { name: 'Xong 50% khối lượng', percent: 40, trigger: { type: 'progress', percent: 50 } },
    { name: 'Hoàn thành 100%', percent: 25, trigger: { type: 'progress', percent: 100 } },
    { name: 'Giữ lại bảo hành', percent: 5, trigger: { type: 'status', status: 'closed' }, retention: true },
  ],
  warrantyMonths: 12,
  validDays: 15,
  exclusions: 'Không gồm điện, nước, đồ nội thất rời.',
  notes: '',
};

export const CreateQuoteBody = z.object({
  estimateId: z.string().min(1),
  priceTier: z.enum(['min', 'median', 'max']).default('median'),
  terms: Terms.partial().default({}),
});

export const UpdateQuoteBody = z.object({
  estimateId: z.string().min(1).optional(),
  priceTier: z.enum(['min', 'median', 'max']).optional(),
  terms: Terms.partial().optional(),
});

export const ReviseQuoteBody = UpdateQuoteBody;

export const RespondBody = z.object({ note: z.string().trim().max(2000).optional() });

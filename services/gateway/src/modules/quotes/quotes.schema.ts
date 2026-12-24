import { z } from 'zod';
import { OnBehalfInput } from '../../shared/on-behalf.js';
import type { QuoteTerms } from '../../store/types.js';
import { ScheduleTerms } from '../schedule/schedule.schema.js';

/** C2 [2.3]: thợ đã xem và đồng ý gửi các đơn giá ước tính. */
export const SendQuoteBody = z.object({ acknowledgeEstimated: z.boolean().optional() });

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

const IsoDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'Ngày dạng YYYY-MM-DD');

/** Điều khoản báo giá (không kèm kiểm chéo, để dùng .partial() khi sửa từng phần). */
const TermsFields = z.object({
  // F1 [6]: không thêm mặc định vào báo giá cũ. PATCH thiếu schedule giữ nguyên.
  schedule: ScheduleTerms.optional(),
  paymentPlan: PaymentPlan,
  warrantyMonths: z.number().int().min(0).max(120),
  validDays: z.number().int().min(1).max(180),
  exclusions: z.string().max(2000),
  notes: z.string().max(2000),
  // Như Proposal của app cũ (in lên PDF): tên báo giá, lời giới thiệu, thời gian thi công dự kiến.
  // Không đặt .default ở đây: .partial() khi sửa sẽ điền '' và xoá giá trị cũ. Bản thiếu trường lấy DEFAULT_TERMS.
  title: z.string().trim().max(200),
  intro: z.string().max(2000),
  startDate: IsoDate.or(z.literal('')),
  endDate: IsoDate.or(z.literal('')),
});

export const Terms = TermsFields.refine(
  (t) => !t.startDate || !t.endDate || t.startDate <= t.endDate,
  'Ngày kết thúc phải sau ngày bắt đầu',
);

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
  title: '',
  intro: '',
  startDate: '',
  endDate: '',
};

export const CreateQuoteBody = z.object({
  estimateId: z.string().min(1),
  priceTier: z.enum(['min', 'median', 'max']).default('median'),
  terms: TermsFields.partial().default({}),
});

export const ReviseQuoteBody = z.object({
  estimateId: z.string().min(1).optional(),
  priceTier: z.enum(['min', 'median', 'max']).optional(),
  terms: TermsFields.partial().optional(),
});

/** F1 [8]: chỉ PATCH nháp nhận null để xoá cấu hình đã lưu. */
export const UpdateQuoteBody = ReviseQuoteBody.extend({
  terms: TermsFields.partial().extend({ schedule: ScheduleTerms.nullish() }).optional(),
});

export const RespondBody = z.object({ note: z.string().trim().max(2000).optional(), onBehalf: OnBehalfInput.optional() });

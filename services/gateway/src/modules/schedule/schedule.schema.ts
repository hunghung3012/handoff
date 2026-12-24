import { z } from 'zod';

/** F1 [6]: cùng giới hạn với estimator, ngày địa phương tính cả hai đầu. */
const day = z.iso.date().refine((v) => v >= '0001-01-01');
const workers = z.int().min(1).max(100);
const days = z.int().min(1).max(3650);
const name = z.string().trim().min(1).max(300);
const dayKind = z.enum(['work', 'wait']);
const ref = z.string().max(133).regex(/^(line:(0|[1-9]\d*)|free:\S.*)$/);
const free = z.object({ id: z.string().trim().min(1).max(128), name, kind: dayKind, days });
const unique = (ids: string[]) => new Set(ids).size === ids.length;
const team = { workers, workSunday: z.boolean() };
const dates = { start: day, end: day, workers };
const ordered = (t: { start: string; end: string }) => t.start <= t.end;

export const ScheduleTerms = z.object({
  ...team,
  order: z.array(ref).max(200).refine(unique, 'Trùng ref').optional(),
  days: z.record(ref, days).refine((v) => Object.keys(v).length <= 200).optional(),
  workersByRef: z.record(ref, workers).refine((v) => Object.keys(v).length <= 200).optional(),
  freeTasks: z.array(free).max(50).refine((list) => unique(list.map((t) => t.id)), 'Trùng id việc tự thêm').default([]),
});
export const PreviewBody = ScheduleTerms.extend({ startDate: day });
export const CreateSchedule = z.object({
  ...team,
  quoteId: z.string().min(1).optional(),
  tasks: z.array(z.object({ ...dates, ref, name: name.optional(), kind: dayKind.optional() })
    .refine(ordered, 'Ngày kết thúc phải từ ngày bắt đầu')
    .refine((t) => !t.ref.startsWith('free:') || (t.name && t.kind), 'Việc tự thêm cần tên và kiểu ngày'))
    .min(1).max(200).refine((list) => unique(list.map((t) => t.ref)), 'Trùng ref'),
});
export const AddTask = z.discriminatedUnion('kind', [
  z.object({ ...dates, kind: z.literal('free'), name, dayKind: dayKind.default('work') }),
  z.object({ ...dates, kind: z.literal('change_order'), changeOrderId: z.string().min(1) }),
]).refine(ordered, 'Ngày kết thúc phải từ ngày bắt đầu');
export const PatchTask = z.strictObject({
  start: day.optional(), end: day.optional(), workers: workers.optional(), name: name.optional(),
  done: z.boolean().optional(), shiftFollowing: z.boolean().default(false),
}).refine((v) => Object.keys(v).some((key) => key !== 'shiftFollowing'), 'Cần có thay đổi');

export type PreviewInput = z.infer<typeof PreviewBody>;
export type CreateInput = z.infer<typeof CreateSchedule>;
export type AddInput = z.infer<typeof AddTask>;
export type PatchInput = z.infer<typeof PatchTask>;

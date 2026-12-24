import { z } from 'zod';

/** F1 [1]: ngày làm YYYY-MM-DD theo giờ Việt Nam, độc lập múi giờ máy chủ. */
export const workDay = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'Asia/Ho_Chi_Minh', year: 'numeric', month: '2-digit', day: '2-digit',
});

const PhotoTag = z.object({
  photoId: z.string().min(1),
  lineIndex: z.number().int().nonnegative().optional(),
  taskId: z.string().min(1).optional(),
  stage: z.enum(['before', 'during', 'after']),
}).refine((t) => t.taskId === undefined || t.lineIndex === undefined, 'Chỉ chọn một việc cho ảnh');

/** F1 [1]: thợ có thể ghi nhật ký độc lập với cập nhật % từng dòng. */
export const ProgressBody = z.object({
  lines: z.array(z.object({ index: z.number().int().min(0), percent: z.number().min(0).max(100) })).default([]),
  workDate: z.iso.date().refine((d) => d >= '0001-01-01' && d <= workDay.format(new Date()), 'Ngày làm không hợp lệ hoặc ở tương lai').optional(),
  workers: z.number().int().min(0).max(100).optional(),
  note: z.string().trim().max(1000).optional(),
  photoIds: z.array(z.string().min(1)).max(10).default([]),
  photoTags: z.array(PhotoTag).max(10).default([]),
  photos: z.undefined({ error: 'Không gửi ảnh dạng chuỗi nữa: tải qua POST /v1/projects/{id}/photos (kind=progress) rồi gửi photoIds' }).optional(),
}).refine(
  (b) => b.lines.length > 0 || !!b.note || b.workers !== undefined || b.photoIds.length > 0,
  'Cần có tiến độ, ghi chú, số thợ hoặc ảnh',
).refine(
  (b) => b.photoTags.every((tag) => b.photoIds.includes(tag.photoId)),
  { path: ['photoTags'], message: 'Ảnh gắn nhãn phải có trong photoIds' },
).refine(
  (b) => new Set(b.photoTags.map((tag) => tag.photoId)).size === b.photoTags.length,
  { path: ['photoTags'], message: 'Mỗi ảnh chỉ nhận một nhãn trong một lần cập nhật' },
);

export type ProgressInput = z.infer<typeof ProgressBody>;

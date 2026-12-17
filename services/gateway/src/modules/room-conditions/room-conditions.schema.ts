import { z } from 'zod';
import { DEFECT_LABELS } from './room-conditions.logic.js';

/** Ảnh đã tải lên dự án (kind survey) đưa vào đánh giá: 1–10 ảnh / lần. */
export const AddPhotosBody = z.object({
  photoIds: z.array(z.string().min(1)).min(1).max(10),
});

/** Tick / bỏ tick 1 loại lỗi của khu vực. */
export const FindingBody = z.object({
  label: z.enum(DEFECT_LABELS),
  checked: z.boolean(),
});

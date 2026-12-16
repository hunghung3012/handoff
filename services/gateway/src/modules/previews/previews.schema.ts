import { z } from 'zod';

const TextureId = z.string().trim().min(1).max(40);

export const PreviewBody = z.object({
  /** Ảnh phòng của dự án (ảnh đo / khảo sát / tiến độ). */
  photoId: z.string().min(1),
  surfaces: z
    .object({ floor: TextureId.optional(), wall: TextureId.optional(), ceiling: TextureId.optional() })
    .refine((s) => s.floor || s.wall || s.ceiling, 'Chọn ít nhất 1 bề mặt (sàn, tường, trần)'),
});

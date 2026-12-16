import { z } from 'zod';

export const MessageBody = z
  .object({
    text: z.string().trim().max(4000).optional(),
    /** Ảnh vật liệu / phòng tham khảo: tải trước qua POST /v1/projects/{id}/photos (kind=survey). */
    photoId: z.string().min(1).optional(),
    /** Sự kiện từ nút trên giao diện. */
    event: z.enum(['proposal_confirmed', 'image_declined']).optional(),
  })
  .refine((b) => b.text || b.photoId || b.event, 'Cần nội dung tin nhắn, ảnh hoặc sự kiện');

const Item = z
  .object({
    roomId: z.string().min(1),
    surface: z.enum(['floor', 'wall', 'ceiling']),
    work: z.string().min(1),
    resourceId: z.string().min(1),
    materialId: z.string().min(1).optional(),
    contractorMaterialId: z.string().min(1).optional(),
    reason: z.string().max(500).optional(),
    alternatives: z.array(z.string()).max(4).optional(),
  })
  .refine((i) => Boolean(i.materialId) !== Boolean(i.contractorMaterialId), 'Mỗi dòng chọn đúng 1: materialId hoặc contractorMaterialId');

/** Thợ sửa / thêm / xoá dòng trên giao diện: gửi lại cả danh sách. */
export const ProposalBody = z.object({ items: z.array(Item).max(60) });

export type ProposalInput = z.infer<typeof ProposalBody>['items'][number];

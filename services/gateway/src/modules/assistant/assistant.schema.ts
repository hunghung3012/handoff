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

/** C5 [4]: client chỉ chọn ảnh, bề mặt và nội thất. Gateway tự tra vật liệu. */
const Surface = z.enum(['floor', 'wall', 'ceiling']);
export const InspectBody = z.strictObject({ photoId: z.string().min(1) });
export const RetextureBody = InspectBody.extend({
  surfaces: z.array(Surface).min(1).max(3).refine((v) => new Set(v).size === v.length),
  furniture: z.strictObject({
    mode: z.enum(['keep_all', 'keep_some', 'remove_all']),
    keep: z.array(z.string().min(1)).max(12).default([]),
  }),
});
export const EditBody = z.strictObject({
  changes: z.array(z.strictObject({
    target: z.enum(['floor', 'wall', 'ceiling', 'furniture', 'lighting', 'other_room_part']),
    action: z.enum(['change', 'remove', 'keep', 'add_back']),
    object: z.string().min(1).max(300).nullish(),
    value: z.string().min(1).max(60).nullish(),
  })).min(1).max(6),
});

/** C5 [4]: hợp đồng nội bộ, không nhận kết quả inspect hay prompt từ app. */
export const Inspection = z.object({
  is_room: z.boolean(),
  room_kind: z.string().nullish(),
  furniture: z.array(z.string().min(1).max(300)).max(12),
  visible_surfaces: z.array(Surface),
});
export const EditDecision = z.object({
  scope: z.enum(['in', 'out']),
  summary_vi: z.string().trim().min(1),
  changes: z.array(z.unknown()),
});
export const GeneratedImage = z.object({
  image_b64: z.base64().min(1),
  caption: z.string(),
  placeholder: z.boolean(),
  prompt_version: z.string().nullish(),
});

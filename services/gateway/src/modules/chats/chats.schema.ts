import { z } from 'zod';

/** E7 [3]: giới hạn tin nhắn (ADR-0015). */
export const CHAT_LIMITS = {
  textMax: 4000,
  attachmentsPerMessage: 10,
  imageMaxBytes: 10 * 1024 * 1024,
  pageDefault: 30,
  pageMax: 50,
} as const;

const Seq = z.coerce.number().int().min(0);

export const MessagesQuery = z
  .object({
    before: Seq.optional(),
    after: Seq.optional(),
    limit: z.coerce.number().int().min(1).max(CHAT_LIMITS.pageMax).default(CHAT_LIMITS.pageDefault),
  })
  .refine((q) => q.before === undefined || q.after === undefined, { message: 'Chỉ dùng before hoặc after' });

export const SendMessageBody = z.object({
  /** Do app sinh; gửi lại cùng giá trị → trả tin cũ, không tạo tin mới. */
  clientMsgId: z.string().regex(/^[A-Za-z0-9_-]{1,64}$/),
  /** G4 [4]: kiểm tra đích trả lời để chặn tin hệ thống. */
  replyToId: z.string().uuid().optional(),
  text: z
    .string()
    .optional()
    .transform((s) => s?.trim() || undefined)
    .refine((s) => s === undefined || s.length <= CHAT_LIMITS.textMax, { message: `Tin nhắn tối đa ${CHAT_LIMITS.textMax} ký tự` }),
  attachmentIds: z
    .array(z.string().uuid())
    .max(CHAT_LIMITS.attachmentsPerMessage)
    .refine((ids) => new Set(ids).size === ids.length, { message: 'Tệp bị trùng' })
    .default([]),
});
export type SendMessageBody = z.infer<typeof SendMessageBody>;

export const ReadBody = z.object({ seq: Seq });

export const UploadFields = z.object({
  /** E7a chỉ nhận ảnh; ghi âm / tệp ở E7b. */
  kind: z.enum(['image']).default('image'),
});

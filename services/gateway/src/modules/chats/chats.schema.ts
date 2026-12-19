import { z } from 'zod';

/** E7 [3]: giới hạn tin nhắn (ADR-0015). */
export const CHAT_LIMITS = {
  textMax: 4000,
  attachmentsPerMessage: 10,
  imageMaxBytes: 10 * 1024 * 1024,
  /** E7b [1]: Cloudinary Free giới hạn tệp raw 10 MB. */
  fileMaxBytes: 10 * 1024 * 1024,
  filesPerUpload: 5,
  audioMaxMs: 185_000,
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
  /** E7b [1]: trả lời trích dẫn một tin cùng cuộc. */
  replyToId: z.string().uuid().optional(),
});
export type SendMessageBody = z.infer<typeof SendMessageBody>;

export const ReadBody = z.object({ seq: Seq });

export const UploadFields = z.object({
  kind: z.enum(['image', 'audio', 'file']).default('image'),
  /** E7b [1]: thời lượng ghi âm app đo, dùng khi kho lưu không trả thời lượng. */
  durationMs: z.coerce.number().int().min(0).max(3_600_000).optional(),
});
export type UploadFields = z.infer<typeof UploadFields>;

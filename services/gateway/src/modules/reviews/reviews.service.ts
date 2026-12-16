import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { clientProject, ownedProject, projectForUser } from '../../shared/access.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import type { ProjectStatus, Review } from '../../store/types.js';

const Star = z.number().int().min(1).max(5);

export const ReviewBody = z.object({
  rating: Star,
  quality: Star.optional(),
  punctuality: Star.optional(),
  communication: Star.optional(),
  comment: z.string().trim().max(2000).optional(),
});
export const ReplyBody = z.object({ reply: z.string().trim().min(1).max(2000) });

/** Khách đánh giá sau khi nhận bàn giao. */
const REVIEWABLE: ProjectStatus[] = ['warranty', 'closed'];

export interface RatingSummary {
  average: number | null;
  count: number;
}

/** Trung bình sao (1 số lẻ). Không phải tiền nên tính ở gateway. */
export function summarize(reviews: Pick<Review, 'rating'>[]): RatingSummary {
  if (!reviews.length) return { average: null, count: 0 };
  const sum = reviews.reduce((s, r) => s + r.rating, 0);
  return { average: Math.round((sum / reviews.length) * 10) / 10, count: reviews.length };
}

/** H4: đánh giá thợ. */
export function reviewsService({ store }: Deps) {
  async function current(projectId: string) {
    return (await store.reviews.listByProject(projectId))[0];
  }

  return {
    async get(user: AuthUser, projectId: string) {
      const p = await projectForUser(store, user, projectId);
      return (await current(p.id)) ?? null;
    },

    /** Khách tạo hoặc sửa đánh giá của dự án mình. */
    async upsert(user: AuthUser, projectId: string, body: z.infer<typeof ReviewBody>) {
      const p = await clientProject(store, user, projectId);
      if (!REVIEWABLE.includes(p.status)) {
        throw new AppError('CONFLICT', 'Đánh giá sau khi nhận bàn giao');
      }
      const data = {
        rating: body.rating,
        ...(body.quality ? { quality: body.quality } : {}),
        ...(body.punctuality ? { punctuality: body.punctuality } : {}),
        ...(body.communication ? { communication: body.communication } : {}),
        ...(body.comment ? { comment: body.comment } : {}),
      };
      const cur = await current(p.id);
      if (cur) return store.reviews.update(cur.id, { ...data, updatedAt: new Date().toISOString() });
      return store.reviews.create({ projectId: p.id, contractorId: p.contractorId, clientUid: user.uid, ...data });
    },

    /** Thợ trả lời 1 lần. */
    async reply(user: AuthUser, projectId: string, body: z.infer<typeof ReplyBody>) {
      const p = await ownedProject(store, user, projectId);
      const cur = await current(p.id);
      if (!cur) throw new AppError('NOT_FOUND', 'Khách chưa đánh giá');
      if (cur.reply) throw new AppError('CONFLICT', 'Đã trả lời đánh giá này');
      return store.reviews.update(cur.id, { reply: body.reply, repliedAt: new Date().toISOString() });
    },

    async summaryOf(contractorId: string) {
      return summarize(await store.reviews.listByContractor(contractorId));
    },
  };
}

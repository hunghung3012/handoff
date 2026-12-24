import { z } from 'zod';
import type { Store } from '../store/store.js';
import type { OnBehalf, Project } from '../store/types.js';
import { clientProject, ownedProject } from './access.js';
import type { AuthUser } from './auth.js';
import { AppError } from './errors.js';

const vietnamDay = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'Asia/Ho_Chi_Minh', year: 'numeric', month: '2-digit', day: '2-digit',
});

/** F1 [3]: chỉ người dùng cung cấp ngày đồng ý, ghi chú và ảnh. */
export const OnBehalfInput = z.strictObject({
  confirmedOn: z.iso.date().refine(
    (date) => date >= '0001-01-01' && date <= vietnamDay.format(new Date()),
    'Ngày khách đồng ý không hợp lệ hoặc ở tương lai',
  ),
  note: z.string().trim().max(2000).optional(),
  photoIds: z.array(z.string().min(1)).max(10).optional(),
});
export type OnBehalfInput = z.infer<typeof OnBehalfInput>;
export const ConfirmationBody = z.object({ onBehalf: OnBehalfInput.optional() });

/** F1 [3]: kiểm quyền trước khi xét ai được xác nhận thay. Không tạo liên kết khách. */
export async function resolveConfirmer(
  store: Store, user: AuthUser, projectId: string, input?: OnBehalfInput, kind: 'handover' | 'payment' = 'handover',
): Promise<{ project: Project; onBehalf?: OnBehalf }> {
  if (user.role === 'client') {
    const project = await clientProject(store, user, projectId);
    if (input) throw new AppError('VALIDATION_ERROR', 'Khách không được gửi onBehalf');
    return { project };
  }
  if (user.role !== 'contractor') throw new AppError('NOT_FOUND', 'Không tìm thấy dự án');
  const project = await ownedProject(store, user, projectId);
  if (!input) throw new AppError('VALIDATION_ERROR', 'Thợ xác nhận thay cần gửi onBehalf');
  const photoIds = input.photoIds && [...new Set(input.photoIds)];
  for (const id of photoIds ?? []) {
    const photo = await store.photos.get(id);
    if (photo?.projectId !== project.id) throw new AppError('NOT_FOUND', 'Không tìm thấy ảnh trong dự án');
    if (photo.kind !== kind) throw new AppError('VALIDATION_ERROR', `Ảnh xác nhận phải thuộc loại ${kind}`);
  }
  return {
    project,
    onBehalf: { ...input, photoIds, confirmedBy: user.uid, confirmedAt: new Date().toISOString() },
  };
}

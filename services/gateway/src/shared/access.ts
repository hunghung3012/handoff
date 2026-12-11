import type { Store } from '../store/store.js';
import type { Project } from '../store/types.js';
import type { AuthUser } from './auth.js';
import { AppError } from './errors.js';

/** Thợ chủ dự án hoặc khách ĐÃ chấp nhận lời mời (AGENTS.md luật 7). Không có quyền = 404. */
export async function projectForUser(store: Store, user: AuthUser, id: string): Promise<Project> {
  const p = await store.projects.get(id);
  const allowed = p && (p.contractorId === user.uid || (p.clientUid !== undefined && p.clientUid === user.uid));
  if (!p || !allowed) throw new AppError('NOT_FOUND', 'Không tìm thấy dự án');
  return p;
}

/** Chỉ thợ chủ dự án. */
export async function ownedProject(store: Store, user: AuthUser, id: string): Promise<Project> {
  const p = await store.projects.get(id);
  if (!p || p.contractorId !== user.uid) throw new AppError('NOT_FOUND', 'Không tìm thấy dự án');
  return p;
}

/** Chỉ khách của dự án (đã chấp nhận lời mời). */
export async function clientProject(store: Store, user: AuthUser, id: string): Promise<Project> {
  const p = await store.projects.get(id);
  if (!p || !p.clientUid || p.clientUid !== user.uid) throw new AppError('NOT_FOUND', 'Không tìm thấy dự án');
  return p;
}

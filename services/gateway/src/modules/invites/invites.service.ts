import type { Deps } from '../../deps.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { assertTransition } from '../../shared/state-machine.js';
import type { Invite, InviteStatus } from '../../store/types.js';
import { INVITE_TRANSITIONS } from './invites.transitions.js';

/**
 * A5–A7: lời mời khách vào dự án (ADR-0003).
 * Khớp CHỈ bằng SĐT/email đã xác thực của tài khoản khách.
 */
export function invitesService({ store }: Deps) {
  function matches(user: AuthUser, inv: Invite) {
    return Boolean(
      (user.verifiedPhone && inv.phoneE164 === user.verifiedPhone) ||
        (user.verifiedEmail && inv.emailLower === user.verifiedEmail),
    );
  }

  async function load(id: string) {
    const inv = await store.invites.get(id);
    if (!inv) throw new AppError('NOT_FOUND', 'Không tìm thấy lời mời');
    return inv;
  }

  async function move(inv: Invite, to: InviteStatus) {
    assertTransition(INVITE_TRANSITIONS, inv.status, to);
    return store.invites.update(inv.id, { status: to, respondedAt: new Date().toISOString() });
  }

  return {
    /** Khách: lời mời đang chờ khớp với SĐT/email đã xác thực. */
    async listMine(user: AuthUser) {
      if (!user.verifiedPhone && !user.verifiedEmail) return [];
      const invites = await store.invites.listByIdentity(user.verifiedPhone, user.verifiedEmail);
      const pending = invites.filter((i) => i.status === 'pending');
      return Promise.all(
        pending.map(async (i) => {
          const p = await store.projects.get(i.projectId);
          return { ...i, project: p ? { id: p.id, name: p.name, address: p.address } : null };
        }),
      );
    },

    async accept(user: AuthUser, id: string) {
      const inv = await load(id);
      if (!matches(user, inv)) throw new AppError('FORBIDDEN', 'Lời mời không dành cho tài khoản này');
      const updated = await move(inv, 'accepted');
      await store.projects.update(inv.projectId, { clientUid: user.uid });
      await store.clients.update(inv.clientId, { linkedUid: user.uid });
      return updated;
    },

    async decline(user: AuthUser, id: string) {
      const inv = await load(id);
      if (!matches(user, inv)) throw new AppError('FORBIDDEN', 'Lời mời không dành cho tài khoản này');
      return move(inv, 'declined');
    },

    async revoke(user: AuthUser, id: string) {
      const inv = await load(id);
      if (inv.contractorId !== user.uid) throw new AppError('FORBIDDEN', 'Không phải dự án của bạn');
      return move(inv, 'revoked');
    },

    async reinvite(user: AuthUser, id: string) {
      const inv = await load(id);
      if (inv.contractorId !== user.uid) throw new AppError('FORBIDDEN', 'Không phải dự án của bạn');
      // Lấy lại SĐT/email mới nhất của hồ sơ khách (thợ có thể vừa sửa).
      const client = await store.clients.get(inv.clientId);
      assertTransition(INVITE_TRANSITIONS, inv.status, 'pending');
      return store.invites.update(inv.id, {
        status: 'pending',
        phoneE164: client?.phoneE164,
        emailLower: client?.emailLower,
      });
    },

    async listForProject(user: AuthUser, projectId: string) {
      const p = await store.projects.get(projectId);
      if (!p || p.contractorId !== user.uid) throw new AppError('NOT_FOUND', 'Không tìm thấy dự án');
      return store.invites.listByProject(projectId);
    },
  };
}

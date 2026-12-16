import type { Deps } from '../../deps.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { normalizeEmail, normalizePhoneVN } from '../../shared/identity.js';
import type { Client } from '../../store/types.js';
import type { ClientProfileBody, CreateClientBody, UpdateClientBody } from './clients.schema.js';
import type { z } from 'zod';

/** SĐT / email đã chuẩn hoá; '' = xoá; undefined = không đổi. Sai định dạng → 400. */
function identity(phone: string | undefined, email: string | undefined) {
  const p = phone === undefined ? undefined : phone.trim() === '' ? null : normalizePhoneVN(phone);
  const e = email === undefined ? undefined : email.trim() === '' ? null : normalizeEmail(email);
  if (phone?.trim() && !p) throw new AppError('VALIDATION_ERROR', 'SĐT không hợp lệ');
  if (email?.trim() && !e) throw new AppError('VALIDATION_ERROR', 'Email không hợp lệ');
  return { phone: p, email: e };
}

/**
 * A3: danh bạ khách của thợ (app cũ: module client — thêm, sửa, xoá, địa chỉ). Chuẩn hoá + chống trùng SĐT/email.
 * Tên / địa chỉ trong danh bạ là của thợ đặt; khách có hồ sơ riêng tự sửa (tên thật, địa chỉ) — thợ thấy kèm.
 */
export function clientsService({ store }: Deps) {
  async function owned(contractorId: string, id: string) {
    const c = await store.clients.get(id);
    if (!c || c.contractorId !== contractorId) throw new AppError('NOT_FOUND', 'Không tìm thấy khách hàng');
    return c;
  }

  /** Kèm hồ sơ khách tự khai (khi khách đã có tài khoản). */
  async function withSelf(c: Client) {
    const u = c.linkedUid ? await store.users.get(c.linkedUid) : undefined;
    return { ...c, ...(u?.displayName ? { selfName: u.displayName } : {}), ...(u?.address ? { selfAddress: u.address } : {}) };
  }

  return {
    async create(contractorId: string, body: CreateClientBody) {
      const { phone, email } = identity(body.phone, body.email);
      const dup = await store.clients.findByIdentity(contractorId, phone ?? undefined, email ?? undefined);
      if (dup) throw new AppError('CONFLICT', 'Khách hàng với SĐT/email này đã có', { clientId: dup.id });
      return store.clients.create({
        contractorId,
        name: body.name,
        ...(phone ? { phoneE164: phone } : {}),
        ...(email ? { emailLower: email } : {}),
        ...(body.address ? { address: body.address } : {}),
        ...(body.note ? { note: body.note } : {}),
      });
    },

    async list(contractorId: string) {
      return Promise.all((await store.clients.listByContractor(contractorId)).map(withSelf));
    },

    async get(contractorId: string, id: string) {
      return withSelf(await owned(contractorId, id));
    },

    /**
     * Thợ sửa danh bạ. Đổi SĐT / email: lời mời đang chờ của khách này chuyển theo (sửa gõ nhầm trước khi khách nhận);
     * khách đã nhận lời mời thì người trong dự án không đổi (luật 7: khớp lúc nhận bằng SĐT/email đã xác thực).
     */
    async update(contractorId: string, id: string, body: UpdateClientBody) {
      const c = await owned(contractorId, id);
      const { phone, email } = identity(body.phone, body.email);
      const nextPhone = phone === undefined ? c.phoneE164 : (phone ?? undefined);
      const nextEmail = email === undefined ? c.emailLower : (email ?? undefined);
      if (!nextPhone && !nextEmail) throw new AppError('VALIDATION_ERROR', 'Cần ít nhất SĐT hoặc email');
      for (const [v, own] of [[nextPhone, c.phoneE164], [nextEmail, c.emailLower]] as const) {
        if (!v || v === own) continue;
        const dup = await store.clients.findByIdentity(contractorId, v === nextPhone ? v : undefined, v === nextEmail ? v : undefined);
        if (dup && dup.id !== c.id) throw new AppError('CONFLICT', 'Khách hàng với SĐT/email này đã có', { clientId: dup.id });
      }
      const updated = await store.clients.update(c.id, {
        ...(body.name ? { name: body.name } : {}),
        phoneE164: nextPhone,
        emailLower: nextEmail,
        ...(body.address !== undefined ? { address: body.address || undefined } : {}),
        ...(body.note !== undefined ? { note: body.note || undefined } : {}),
        updatedAt: new Date().toISOString(),
      });
      if (nextPhone !== c.phoneE164 || nextEmail !== c.emailLower) {
        const projects = (await store.projects.listByContractor(contractorId)).filter((p) => p.clientId === c.id);
        for (const p of projects) {
          for (const i of await store.invites.listByProject(p.id)) {
            if (i.clientId === c.id && i.status === 'pending') {
              await store.invites.update(i.id, { phoneE164: nextPhone, emailLower: nextEmail });
            }
          }
        }
      }
      return withSelf(updated);
    },

    /** Xoá khách chưa có dự án (có dự án thì giữ để còn lịch sử hợp đồng). */
    async remove(contractorId: string, id: string) {
      const c = await owned(contractorId, id);
      const used = (await store.projects.listByContractor(contractorId)).some((p) => p.clientId === c.id);
      if (used) throw new AppError('CONFLICT', 'Khách đang có dự án, không xoá được');
      await store.clients.remove(c.id);
    },

    /** Hồ sơ của chính khách (khách xem / sửa). */
    async myProfile(user: AuthUser) {
      const u = await store.users.get(user.uid);
      return { displayName: u?.displayName ?? null, address: u?.address ?? null, phone: user.verifiedPhone ?? u?.phoneE164 ?? null };
    },

    async updateMyProfile(user: AuthUser, body: z.infer<typeof ClientProfileBody>) {
      const u = await store.users.get(user.uid);
      // Đăng nhập ảo (dev) chưa có bản ghi users: tạo kèm vai khách.
      const { id: _id, createdAt: _c, updatedAt: _u, ...rest } = u ?? {
        id: '', createdAt: '', updatedAt: '', role: 'client' as const,
        ...(user.verifiedPhone ? { phoneE164: user.verifiedPhone } : {}),
      };
      await store.users.upsert(user.uid, { ...rest, displayName: body.displayName, address: body.address || undefined });
      return this.myProfile(user);
    },
  };
}

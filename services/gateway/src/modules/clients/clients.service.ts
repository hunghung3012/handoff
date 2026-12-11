import type { Deps } from '../../deps.js';
import { AppError } from '../../shared/errors.js';
import { normalizeEmail, normalizePhoneVN } from '../../shared/identity.js';
import type { CreateClientBody } from './clients.schema.js';

/** A3: thợ thêm khách hàng. Nguồn: App cũ (module client) + Mới (chuẩn hoá, chống trùng). */
export function clientsService({ store }: Deps) {
  return {
    async create(contractorId: string, body: CreateClientBody) {
      const phoneE164 = body.phone ? normalizePhoneVN(body.phone) : undefined;
      const emailLower = body.email ? normalizeEmail(body.email) : undefined;
      if (body.phone && !phoneE164) throw new AppError('VALIDATION_ERROR', 'SĐT không hợp lệ');
      if (body.email && !emailLower) throw new AppError('VALIDATION_ERROR', 'Email không hợp lệ');
      const dup = await store.clients.findByIdentity(contractorId, phoneE164 ?? undefined, emailLower ?? undefined);
      if (dup) throw new AppError('CONFLICT', 'Khách hàng với SĐT/email này đã có', { clientId: dup.id });
      return store.clients.create({
        contractorId,
        name: body.name,
        ...(phoneE164 ? { phoneE164 } : {}),
        ...(emailLower ? { emailLower } : {}),
      });
    },
    list: (contractorId: string) => store.clients.listByContractor(contractorId),
    async get(contractorId: string, id: string) {
      const c = await store.clients.get(id);
      if (!c || c.contractorId !== contractorId) throw new AppError('NOT_FOUND', 'Không tìm thấy khách hàng');
      return c;
    },
  };
}

import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { devLoginAllowed } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { normalizeEmail, normalizePhoneVN } from '../../shared/identity.js';

const RegisterBody = z.object({
  role: z.enum(['contractor', 'client']),
  displayName: z.string().trim().min(1).max(120).optional(),
});

/** A1, A4: chế độ đăng nhập, tài khoản hiện tại, chọn vai trò lần đầu (Firebase). */
export async function authRoutes(app: FastifyInstance, { config, store }: Deps) {
  /** Công khai: app hiện đúng màn đăng nhập. */
  app.get('/v1/auth/config', async () => ({ mode: config.AUTH_MODE, allowDevLogin: devLoginAllowed(config) }));

  /** Ai đang đăng nhập: role=null nghĩa là đã đăng nhập Firebase nhưng chưa chọn vai trò. */
  app.get('/v1/me', async (req) => {
    if (req.user) return { uid: req.user.uid, role: req.user.role, phone: req.user.verifiedPhone, email: req.user.verifiedEmail, dev: !req.identity };
    if (req.identity) {
      return { uid: req.identity.uid, role: null, phone: req.identity.phone, email: req.identity.email, dev: false };
    }
    throw new AppError('UNAUTHORIZED', 'Chưa đăng nhập');
  });

  /** Chọn vai trò 1 lần sau lần đăng nhập Firebase đầu tiên. Đã có vai trò → 409 (đổi vai trò = admin). */
  app.post('/v1/auth/register', async (req, reply) => {
    const id = req.identity;
    if (!id) throw new AppError('UNAUTHORIZED', 'Cần đăng nhập Firebase');
    if (await store.users.get(id.uid)) throw new AppError('CONFLICT', 'Tài khoản đã có vai trò');
    const b = RegisterBody.parse(req.body);
    const phone = id.phone ? normalizePhoneVN(id.phone) : null;
    const email = id.email ? normalizeEmail(id.email) : null;
    reply.status(201);
    return store.users.upsert(id.uid, {
      role: b.role,
      ...(phone ? { phoneE164: phone } : {}),
      ...(email ? { emailLower: email } : {}),
      ...(b.displayName ? { displayName: b.displayName } : {}),
    });
  });
}

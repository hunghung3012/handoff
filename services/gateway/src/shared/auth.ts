import type { FastifyInstance, FastifyRequest } from 'fastify';
import type { Config } from '../config.js';
import type { Store } from '../store/store.js';
import { AppError } from './errors.js';
import { normalizeEmail, normalizePhoneVN } from './identity.js';
import type { TokenVerifier, VerifiedIdentity } from './token-verifier.js';

export type Role = 'contractor' | 'client' | 'admin';

export interface AuthUser {
  uid: string;
  role: Role;
  /** Chỉ có khi đã xác thực (OTP / email_verified). ADR-0003 */
  verifiedPhone?: string;
  verifiedEmail?: string;
}

declare module 'fastify' {
  interface FastifyRequest {
    /** Đã đăng nhập VÀ đã có vai trò. */
    user?: AuthUser;
    /** Đã đăng nhập Firebase (có thể chưa chọn vai trò). */
    identity?: VerifiedIdentity;
  }
}

const ROLES: readonly Role[] = ['contractor', 'client', 'admin'];

/** Đường dẫn không cần đăng nhập. */
// Webhook SePay tự xác thực bằng API Key / HMAC (header Authorization không phải token Firebase);
// trang test G4, B6 chỉ là HTML (API chúng gọi vẫn cần đăng nhập).
// E7 [4]: /v1/chats/ws tự xác thực bằng vé 1 lần (xin vé ở /v1/chats/ws-ticket, cần đăng nhập).
// Tài liệu API (/v1/docs, /v1/openapi.json) chỉ được đăng ký ở dev (API_DOCS), ở prod 2 đường dẫn này 404.
const PUBLIC = new Set([
  '/health', '/v1/auth/config', '/v1/webhooks/sepay', '/dev/bank-transfers', '/dev/wall-condition', '/v1/chats/ws',
  '/v1/openapi.json', '/v1/docs',
]);

/** Dev: X-Dev-User: uid:role[:phone][:email]. Coi như đã xác thực. */
function parseDevUser(header: string): AuthUser {
  const [uid, role, ...rest] = header.split(':');
  if (!uid || !role || !ROLES.includes(role as Role)) {
    throw new AppError('UNAUTHORIZED', 'X-Dev-User phải có dạng uid:role[:phone][:email]');
  }
  const user: AuthUser = { uid, role: role as Role };
  for (const part of rest) {
    const phone = normalizePhoneVN(part);
    const email = normalizeEmail(part);
    if (phone) user.verifiedPhone = phone;
    else if (email) user.verifiedEmail = email;
  }
  return user;
}

/** Đăng nhập ảo có được phép không: luôn ở AUTH_MODE=dev; ở firebase chỉ khi ALLOW_DEV_LOGIN=true (không bật ở production). */
export const devLoginAllowed = (config: Config) => config.AUTH_MODE === 'dev' || config.ALLOW_DEV_LOGIN;

/**
 * Xác thực mỗi request:
 * - Header X-Dev-User (đăng nhập ảo) nếu được phép.
 * - Authorization: Bearer <Firebase ID token> khi AUTH_MODE=firebase → danh tính đã xác minh;
 *   vai trò lấy từ bảng users (chọn 1 lần sau lần đăng nhập đầu: POST /v1/auth/register).
 */
export function registerAuth(app: FastifyInstance, config: Config, store: Store, verifier: TokenVerifier) {
  app.addHook('onRequest', async (req) => {
    if (req.method === 'OPTIONS' || PUBLIC.has(req.url.split('?')[0]!)) return;
    const dev = req.headers['x-dev-user'];
    if (typeof dev === 'string') {
      if (!devLoginAllowed(config)) throw new AppError('UNAUTHORIZED', 'Đăng nhập ảo đang tắt (ALLOW_DEV_LOGIN=false)');
      req.user = parseDevUser(dev);
      return;
    }
    const authz = req.headers.authorization;
    if (config.AUTH_MODE !== 'firebase' || !authz) return;
    const identity = await verifier.verify(authz.replace(/^Bearer\s+/i, ''));
    req.identity = identity;
    const u = await store.users.get(identity.uid);
    if (u) {
      const phone = identity.phone ? normalizePhoneVN(identity.phone) : null;
      const email = identity.email ? normalizeEmail(identity.email) : null;
      req.user = {
        uid: identity.uid,
        role: u.role,
        ...(phone ? { verifiedPhone: phone } : {}),
        ...(email ? { verifiedEmail: email } : {}),
      };
    }
  });
}

/** Quản trị: vai 'admin' (đăng nhập ảo) hoặc uid nằm trong ADMIN_UIDS. */
export function isAdmin(user: AuthUser, config: Config) {
  return user.role === 'admin' || config.ADMIN_UIDS.includes(user.uid);
}

export function requireAdmin(req: FastifyRequest, config: Config): AuthUser {
  const u = requireUser(req);
  if (!isAdmin(u, config)) throw new AppError('FORBIDDEN', 'Cần quyền quản trị');
  return u;
}

export function requireUser(req: FastifyRequest, ...roles: Role[]): AuthUser {
  if (!req.user) {
    if (req.identity) throw new AppError('ROLE_REQUIRED', 'Tài khoản chưa chọn vai trò (thợ / khách)');
    throw new AppError('UNAUTHORIZED', 'Chưa đăng nhập');
  }
  if (roles.length && !roles.includes(req.user.role)) {
    throw new AppError('FORBIDDEN', `Cần vai trò: ${roles.join(', ')}`);
  }
  return req.user;
}

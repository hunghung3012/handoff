import type { FastifyInstance, FastifyRequest } from 'fastify';
import type { Config } from '../config.js';
import { AppError } from './errors.js';
import { normalizeEmail, normalizePhoneVN } from './identity.js';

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
    user?: AuthUser;
  }
}

const ROLES: readonly Role[] = ['contractor', 'client', 'admin'];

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

async function verifyFirebase(authorization: string): Promise<AuthUser> {
  const token = authorization.replace(/^Bearer\s+/i, '');
  const { getAuth } = await import('firebase-admin/auth');
  const t = await getAuth().verifyIdToken(token);
  const role = (t.role as Role | undefined) ?? 'client';
  return {
    uid: t.uid,
    role,
    verifiedPhone: t.phone_number ? normalizePhoneVN(t.phone_number) ?? undefined : undefined,
    verifiedEmail: t.email && t.email_verified ? normalizeEmail(t.email) ?? undefined : undefined,
  };
}

export function registerAuth(app: FastifyInstance, config: Config) {
  app.addHook('onRequest', async (req) => {
    if (req.url === '/health' || req.method === 'OPTIONS') return;
    if (config.AUTH_MODE === 'dev') {
      const h = req.headers['x-dev-user'];
      if (typeof h === 'string') req.user = parseDevUser(h);
    } else if (req.headers.authorization) {
      try {
        req.user = await verifyFirebase(req.headers.authorization);
      } catch {
        throw new AppError('UNAUTHORIZED', 'Token không hợp lệ');
      }
    }
  });
}

export function requireUser(req: FastifyRequest, ...roles: Role[]): AuthUser {
  if (!req.user) throw new AppError('UNAUTHORIZED', 'Chưa đăng nhập');
  if (roles.length && !roles.includes(req.user.role)) {
    throw new AppError('FORBIDDEN', `Cần vai trò: ${roles.join(', ')}`);
  }
  return req.user;
}

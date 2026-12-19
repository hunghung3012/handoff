import { randomBytes } from 'node:crypto';
import type { AuthUser } from '../shared/auth.js';

/**
 * E7 [4]: vé mở WebSocket. Trình duyệt không gửi được header Authorization khi mở socket, nên app xin vé qua HTTP
 * (đã đăng nhập như mọi API) rồi mở `?ticket=`. Vé dùng 1 lần, sống ngắn, chỉ ở RAM; không để ID token trong URL
 * (URL hay bị ghi vào log).
 */
export function createWsTickets({ ttlMs = 30_000, now = Date.now }: { ttlMs?: number; now?: () => number } = {}) {
  const tickets = new Map<string, { user: AuthUser; expiresAt: number }>();
  return {
    ttlS: Math.round(ttlMs / 1000),
    issue(user: AuthUser): string {
      const t = now();
      for (const [k, v] of tickets) if (v.expiresAt <= t) tickets.delete(k);
      const ticket = randomBytes(32).toString('base64url');
      tickets.set(ticket, { user, expiresAt: t + ttlMs });
      return ticket;
    },
    /** Hợp lệ → người dùng của vé; vé bị xoá ngay (dùng lại / hết hạn / sai → undefined). */
    redeem(ticket: string | undefined): AuthUser | undefined {
      if (!ticket) return undefined;
      const v = tickets.get(ticket);
      tickets.delete(ticket);
      return v && v.expiresAt > now() ? v.user : undefined;
    },
  };
}

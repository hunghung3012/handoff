import { AppError } from './errors.js';

/**
 * Giới hạn tần suất trong RAM theo khoá (thường là uid): tối đa `limit` lần trong cửa sổ `windowMs` trượt.
 * Đủ cho 1 instance gateway; chạy nhiều instance thì thay bằng bản dùng Redis với cùng hàm `hit`.
 */
export function createRateLimiter({ limit, windowMs, now = Date.now, message = (s) => `Gọi bản đồ quá nhiều, thử lại sau ${s} giây` }: {
  limit: number; windowMs: number; now?: () => number; message?: (retryS: number) => string;
}) {
  const hits = new Map<string, number[]>();
  return {
    /** Ghi nhận 1 lần gọi; vượt giới hạn → RATE_LIMITED (429). */
    hit(key: string) {
      const t = now();
      const recent = (hits.get(key) ?? []).filter((x) => t - x < windowMs);
      if (recent.length >= limit) {
        hits.set(key, recent);
        const retryS = Math.ceil((recent[0]! + windowMs - t) / 1000);
        throw new AppError('RATE_LIMITED', message(retryS), { retryAfterS: retryS });
      }
      recent.push(t);
      hits.set(key, recent);
      // Dọn khoá cũ để Map không phình mãi.
      if (hits.size > 10_000) for (const [k, v] of hits) if (t - v[v.length - 1]! >= windowMs) hits.delete(k);
    },
  };
}

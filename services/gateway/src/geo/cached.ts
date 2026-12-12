import type { GeoHit } from './place.js';
import type { GeoProvider } from './provider.js';

/**
 * Bọc 1 provider bằng cache ngắn hạn trong RAM (LRU theo thứ tự chèn, có TTL): giảm số lần gọi trả phí
 * khi người dùng kéo ghim qua lại / gõ lại cùng địa chỉ. Khoá làm tròn toạ độ ~1 m.
 */
export function createCachedProvider(
  inner: GeoProvider,
  { ttlMs, maxEntries, now = Date.now }: { ttlMs: number; maxEntries: number; now?: () => number },
): GeoProvider {
  const cache = new Map<string, { at: number; value: Promise<unknown> }>();
  function memo<T>(key: string, load: () => Promise<T>): Promise<T> {
    const hit = cache.get(key);
    if (hit && now() - hit.at < ttlMs) return hit.value as Promise<T>;
    cache.delete(key);
    const value = load();
    cache.set(key, { at: now(), value });
    // Lỗi không được cache.
    value.catch(() => cache.get(key)?.value === value && cache.delete(key));
    while (cache.size > maxEntries) cache.delete(cache.keys().next().value!);
    return value;
  }
  const r5 = (x: number) => x.toFixed(5);
  return {
    name: inner.name,
    reverse: (at) => memo<GeoHit | null>(`r|${r5(at.lat)},${r5(at.lng)}`, () => inner.reverse(at)),
    search: (q, opts = {}) => {
      // Điểm "gần" chỉ để xếp hạng: làm tròn ~1 km để cache vẫn trúng khi bản đồ xê dịch.
      const near = opts.near ? `${opts.near.lat.toFixed(2)},${opts.near.lng.toFixed(2)}` : '';
      return memo<GeoHit[]>(`s|${q.trim().toLowerCase()}|${near}|${opts.limit ?? ''}`, () => inner.search(q, opts));
    },
  };
}

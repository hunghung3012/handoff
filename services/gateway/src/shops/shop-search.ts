import type { LatLng } from '../geo/provider.js';

/** 1 cửa hàng tìm được quanh 1 điểm (C7). Số sao / lượt đánh giá là của Google Maps, không phải của Handoff. */
export interface ShopHit {
  /** Khoá ổn định để gộp trùng giữa các từ khoá: placeId Google, không có thì cid, không có thì tên + địa chỉ. */
  id: string;
  /** Mã cửa hàng trên Google Maps: mở thẳng trang cửa hàng (https://www.google.com/maps?cid=...). */
  cid: string | null;
  name: string;
  address: string;
  lat: number;
  lng: number;
  /** 1–5, null nếu chưa ai chấm. */
  rating: number | null;
  ratingCount: number;
  phone: string | null;
  website: string | null;
  /** Loại hình theo Google, vd. "Cửa hàng vật liệu xây dựng". */
  category: string | null;
  /** Giờ mở cửa theo thứ trong tuần ("Thứ Hai" → "07:00–17:00"), nguyên văn Google. */
  openingHours: Record<string, string> | null;
  thumbnailUrl: string | null;
}

/**
 * Nhà cung cấp tìm cửa hàng quanh 1 toạ độ. Cài bằng Serper (Google Maps) ở serper.ts; đổi nhà cung cấp
 * (Google Places, Goong…) = thêm 1 bản cài interface này. docs/03-services/gateway.md#tìm-cửa-hàng.
 */
export interface ShopSearchProvider {
  readonly name: string;
  nearby(q: string, at: LatLng): Promise<ShopHit[]>;
}

/** Khoảng cách đường chim bay (km) theo công thức haversine. Chỉ để sắp xếp / hiển thị, không phải quãng đường đi. */
export function distanceKm(a: LatLng, b: LatLng): number {
  const R = 6371.0088;
  const rad = (d: number) => (d * Math.PI) / 180;
  const dLat = rad(b.lat - a.lat);
  const dLng = rad(b.lng - a.lng);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(h)));
}

/**
 * Bọc provider bằng cache RAM có TTL (mặc định 24 giờ): cùng từ khoá, cùng khu vực (toạ độ làm tròn ~1 km)
 * thì không gọi lại, đỡ tốn lượt trả phí. Lỗi không được cache.
 */
export function createCachedShopSearch(
  inner: ShopSearchProvider,
  { ttlMs, maxEntries, now = Date.now }: { ttlMs: number; maxEntries: number; now?: () => number },
): ShopSearchProvider {
  const cache = new Map<string, { at: number; value: Promise<ShopHit[]> }>();
  return {
    name: inner.name,
    nearby(q, at) {
      const key = `${q.trim().toLowerCase()}|${at.lat.toFixed(2)},${at.lng.toFixed(2)}`;
      const hit = cache.get(key);
      if (hit && now() - hit.at < ttlMs) return hit.value;
      cache.delete(key);
      const value = inner.nearby(q, at);
      cache.set(key, { at: now(), value });
      value.catch(() => cache.get(key)?.value === value && cache.delete(key));
      while (cache.size > maxEntries) cache.delete(cache.keys().next().value!);
      return value;
    },
  };
}

import { z } from 'zod';

/**
 * Địa điểm chuẩn hoá dùng chung cho mọi bảng có vị trí (dự án, văn phòng thợ, sau này: kho vật liệu…).
 * Postgres lưu bằng kiểu `place` (DOMAIN jsonb có CHECK, migration 0007_place). ADR-0008.
 */
export const PLACE_SOURCES = ['map', 'gps', 'search', 'manual'] as const;
export type PlaceSource = (typeof PLACE_SOURCES)[number];

export const GEO_PROVIDERS = ['mapbox', 'nominatim', 'fake'] as const;
export type GeoProviderName = (typeof GEO_PROVIDERS)[number];

export interface Place {
  lat: number;
  lng: number;
  /** Địa chỉ dạng chữ tại thời điểm chọn (không tự đổi khi nhà cung cấp đổi dữ liệu). */
  addressText: string;
  /** Id của nhà cung cấp (mapbox_id, OSM place_id) nếu chọn từ kết quả dò. */
  placeId?: string;
  provider?: GeoProviderName;
  /** Người dùng chọn bằng cách nào: kéo bản đồ, GPS, tìm kiếm, gõ tay. */
  source: PlaceSource;
}

/** Kết quả dò địa chỉ (chưa có `source`: người dùng chưa chọn). */
export type GeoHit = Omit<Place, 'source'>;

/** Body API cho một địa điểm. Dùng lại trong schema của module khác: `location: PlaceInput.optional()`. */
export const PlaceInput = z.object({
  lat: z.number().min(-90).max(90),
  lng: z.number().min(-180).max(180),
  addressText: z.string().trim().min(1).max(300),
  placeId: z.string().trim().min(1).max(200).optional(),
  provider: z.enum(GEO_PROVIDERS).optional(),
  source: z.enum(PLACE_SOURCES).default('map'),
});

/** Chuẩn hoá (bỏ khoá undefined) trước khi lưu. */
export function toPlace(p: z.infer<typeof PlaceInput>): Place {
  return {
    lat: p.lat,
    lng: p.lng,
    addressText: p.addressText,
    ...(p.placeId ? { placeId: p.placeId } : {}),
    ...(p.provider ? { provider: p.provider } : {}),
    source: p.source,
  };
}

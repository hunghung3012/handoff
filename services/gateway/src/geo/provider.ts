import type { GeoHit, GeoProviderName } from './place.js';

export interface LatLng {
  lat: number;
  lng: number;
}

/**
 * Nhà cung cấp dữ liệu bản đồ phía server. App luôn gọi qua gateway (/v1/geo/*) để token và giới hạn
 * tần suất nằm ở một chỗ. Thêm khả năng mới (vd. route/distance) = thêm phương thức ở đây + cài ở từng provider.
 * ADR-0008, docs/03-services/gateway.md#bản-đồ.
 */
export interface GeoProvider {
  readonly name: GeoProviderName;
  /** Toạ độ → địa chỉ gần nhất. */
  reverse(at: LatLng): Promise<GeoHit | null>;
  /** Chuỗi địa chỉ → tối đa `limit` kết quả, ưu tiên gần `near`. */
  search(q: string, opts?: { near?: LatLng; limit?: number }): Promise<GeoHit[]>;
}

/** Thiết lập chung cho mọi provider (đọc từ config). */
export interface GeoOptions {
  /** ISO 3166-1 alpha-2, chữ thường, phân cách dấu phẩy. Mặc định 'vn'. */
  country: string;
  /** Ngôn ngữ địa chỉ trả về. Mặc định 'vi'. */
  language: string;
}

import { fold } from './text.js';

export const DEFAULT_REGION = 'da-nang';

/** B1 [2.1]: bỏ tên nước và mã bưu chính, tránh nhầm tên đường với thành phố. */
export function regionOf(address: string, fallback = DEFAULT_REGION): string {
  const parts = fold(address).replace(/[.-]/g, ' ').replace(/\s+/g, ' ').replace(/\bthanh pho\b/g, 'tp').split(',')
    .map((part) => part.trim().replace(/(?:^| )(?:viet ?nam|vn|\d{5,6})(?: (?:viet ?nam|vn|\d{5,6}))*$/, '').trim())
    .filter(Boolean);
  for (const part of parts.slice(-2).reverse()) {
    if (/(?:^| )(?:duong|pho|ngo|hem|street) (?:ha ?noi|da ?nang|ho chi minh|sai ?gon)$/.test(part)) break;
    const city = part.match(/(?:^| )(?:tp ?)?(ha ?noi|da ?nang|ho ?chi ?minh|hcm|sai ?gon)(?: city)?$/)?.[1];
    if (city) {
      if (city.replaceAll(' ', '') === 'hanoi') return 'ha-noi';
      if (city.replaceAll(' ', '') === 'danang') return DEFAULT_REGION;
      return 'ho-chi-minh';
    }
    // Chỉ lùi qua một thành phần cấp dưới. Tên tỉnh khác ở cuối phải thắng tên đường phía trước.
    if (!/^(quan|huyen|phuong|xa|thi xa|thi tran|q|p|district) /.test(part)) break;
  }
  return fallback;
}

/** B1 [2.2]: dữ liệu trước 0031 không tự đổi giá khi sửa địa chỉ. */
export function migrateProjectRegion(project: { region: string; regionSource?: 'address' | 'manual' }) {
  if (project.regionSource) return;
  if (project.region === 'ha-noi') project.region = DEFAULT_REGION;
  project.regionSource = 'manual';
}

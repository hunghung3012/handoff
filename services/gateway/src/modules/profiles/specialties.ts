/** A2: chuyên môn của thợ (mã cố định → nhãn). Thêm mã = thêm 1 dòng, không đổi DB. */
export const CONTRACTOR_SPECIALTIES = [
  { id: 'finishing', name: 'Hoàn thiện trọn gói' },
  { id: 'tiling', name: 'Ốp lát gạch, đá' },
  { id: 'painting', name: 'Sơn bả' },
  { id: 'ceiling', name: 'Trần thạch cao' },
  { id: 'wood-flooring', name: 'Sàn gỗ' },
  { id: 'waterproofing', name: 'Chống thấm' },
  { id: 'masonry', name: 'Xây trát' },
  { id: 'electrical-plumbing', name: 'Điện nước' },
] as const;

export const SPECIALTY_IDS = CONTRACTOR_SPECIALTIES.map((s) => s.id) as [string, ...string[]];

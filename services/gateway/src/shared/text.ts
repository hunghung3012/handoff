/** Chữ thường, bỏ dấu tiếng Việt (đ → d), gộp khoảng trắng: tìm kiếm không dấu (giống estimator/materials.fold). */
export function fold(s: string | undefined | null): string {
  return (s ?? '')
    .replace(/đ/g, 'd')
    .replace(/Đ/g, 'D')
    .normalize('NFD')
    .replace(/\p{M}/gu, '')
    .toLowerCase()
    .replace(/\s+/g, ' ')
    .trim();
}

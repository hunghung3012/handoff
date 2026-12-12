/** Đổi khoá snake_case (API Python) → camelCase (API gateway). Chỉ đổi khoá, không đổi giá trị. */
export function camelize<T = unknown>(v: unknown): T {
  if (Array.isArray(v)) return v.map((x) => camelize(x)) as T;
  if (v && typeof v === 'object') {
    return Object.fromEntries(
      Object.entries(v).map(([k, x]) => [k.replace(/_([a-z0-9])/g, (_, c: string) => c.toUpperCase()), camelize(x)]),
    ) as T;
  }
  return v as T;
}
/** Ngược lại camelize: khoá camelCase (gateway) → snake_case (API Python). */
export function snakeize<T = unknown>(v: unknown): T {
  if (Array.isArray(v)) return v.map((x) => snakeize(x)) as T;
  if (v && typeof v === 'object') {
    return Object.fromEntries(
      Object.entries(v).map(([k, x]) => [k.replace(/[A-Z]/g, (c) => `_${c.toLowerCase()}`), snakeize(x)]),
    ) as T;
  }
  return v as T;
}

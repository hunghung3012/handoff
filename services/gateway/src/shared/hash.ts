import { createHash } from 'node:crypto';

/** JSON với khoá sắp xếp ổn định → cùng dữ liệu luôn ra cùng chuỗi. */
export function stableStringify(v: unknown): string {
  if (Array.isArray(v)) return `[${v.map(stableStringify).join(',')}]`;
  if (v && typeof v === 'object') {
    const o = v as Record<string, unknown>;
    return `{${Object.keys(o)
      .filter((k) => o[k] !== undefined)
      .sort()
      .map((k) => `${JSON.stringify(k)}:${stableStringify(o[k])}`)
      .join(',')}}`;
  }
  return JSON.stringify(v);
}

export const sha256 = (v: unknown) => createHash('sha256').update(stableStringify(v)).digest('hex');

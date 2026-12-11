/** Chuẩn hoá SĐT Việt Nam về E.164 (+84xxxxxxxxx) và email về chữ thường. */

export function normalizePhoneVN(input: string): string | null {
  const digits = input.trim().replace(/[\s.\-()]/g, '');
  let rest: string;
  if (digits.startsWith('+84')) rest = digits.slice(3);
  else if (digits.startsWith('84') && digits.length === 11) rest = digits.slice(2);
  else if (digits.startsWith('0')) rest = digits.slice(1);
  else return null;
  return /^[35789]\d{8}$/.test(rest) ? `+84${rest}` : null;
}

export function normalizeEmail(input: string): string | null {
  const e = input.trim().toLowerCase();
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e) ? e : null;
}

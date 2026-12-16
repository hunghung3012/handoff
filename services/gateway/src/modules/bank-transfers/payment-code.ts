import { randomInt } from 'node:crypto';

/**
 * G4: mã thanh toán = nội dung chuyển khoản, vd. HD7K2Q9X.
 * Bỏ ký tự dễ nhầm khi khách gõ tay (0/O, 1/I/L). 6 ký tự từ 31 ký tự ≈ 887 triệu mã.
 */
const ALPHABET = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
export const CODE_LENGTH = 6;

export function generatePaymentCode(prefix: string): string {
  let s = prefix;
  for (let i = 0; i < CODE_LENGTH; i++) s += ALPHABET[randomInt(ALPHABET.length)];
  return s;
}

/**
 * Tìm mã trong nội dung ngân hàng trả về. Ngân hàng hay đổi chữ hoa/thường, chèn mã giao dịch,
 * tên người chuyển trước/sau → tìm theo mẫu, không so cả chuỗi.
 */
export function findPaymentCode(content: string, prefix: string): string | undefined {
  const m = new RegExp(`${prefix}[${ALPHABET}]{${CODE_LENGTH}}(?![0-9A-Z])`).exec(content.toUpperCase());
  return m?.[0];
}

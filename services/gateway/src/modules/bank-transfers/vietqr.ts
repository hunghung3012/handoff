/**
 * G4: dựng chuỗi VietQR (chuẩn EMVCo QR của NAPAS, dịch vụ "chuyển nhanh đến tài khoản" QRIBFTTA).
 * Không gọi dịch vụ ngoài: app nào cũng tự vẽ QR từ chuỗi này (Flutter: qr_flutter; web test: SVG từ gateway).
 *
 * Mỗi trường là TLV: id 2 số + độ dài 2 số + giá trị. Cuối chuỗi là CRC-16/CCITT-FALSE (trường 63).
 */

/** Tiền và nội dung có trong QR → QR "động" (01 = 12); app ngân hàng điền sẵn, khách không sửa số tiền. */
export interface VietQrInput {
  bin: string;
  accountNo: string;
  amountVnd: number;
  /** Nội dung chuyển khoản. Chỉ chữ/số không dấu để ngân hàng không cắt hay đổi ký tự. */
  content: string;
}

const tlv = (id: string, value: string) => {
  if (value.length > 99) throw new Error(`Trường ${id} dài quá 99 ký tự`);
  return `${id}${String(value.length).padStart(2, '0')}${value}`;
};

/** CRC-16/CCITT-FALSE: poly 0x1021, init 0xFFFF, không đảo bit, không XOR cuối. */
export function crc16(s: string): string {
  let crc = 0xffff;
  for (const byte of Buffer.from(s, 'utf8')) {
    crc ^= byte << 8;
    for (let i = 0; i < 8; i++) crc = crc & 0x8000 ? ((crc << 1) ^ 0x1021) & 0xffff : (crc << 1) & 0xffff;
  }
  return crc.toString(16).toUpperCase().padStart(4, '0');
}

export function buildVietQr(x: VietQrInput): string {
  if (!/^\d{6}$/.test(x.bin)) throw new Error('BIN ngân hàng phải 6 số');
  if (!/^[0-9A-Za-z]{1,19}$/.test(x.accountNo)) throw new Error('Số tài khoản không hợp lệ');
  if (!Number.isSafeInteger(x.amountVnd) || x.amountVnd <= 0) throw new Error('Số tiền phải là số nguyên đồng > 0');
  if (!/^[0-9A-Za-z ]{1,25}$/.test(x.content)) throw new Error('Nội dung chỉ gồm chữ/số không dấu, tối đa 25 ký tự');
  const merchant = tlv('00', 'A000000727') + tlv('01', tlv('00', x.bin) + tlv('01', x.accountNo)) + tlv('02', 'QRIBFTTA');
  const body =
    tlv('00', '01') +
    tlv('01', '12') +
    tlv('38', merchant) +
    tlv('53', '704') + // VND
    tlv('54', String(x.amountVnd)) +
    tlv('58', 'VN') +
    tlv('62', tlv('08', x.content)) +
    '6304';
  return body + crc16(body);
}

/** Đọc ngược chuỗi TLV (dùng trong test và để kiểm QR trước khi trả cho app). */
export function parseTlv(s: string): Record<string, string> {
  const out: Record<string, string> = {};
  let i = 0;
  while (i < s.length) {
    const id = s.slice(i, i + 2);
    const len = Number(s.slice(i + 2, i + 4));
    if (!/^\d{2}$/.test(id) || !Number.isInteger(len)) throw new Error(`TLV hỏng ở vị trí ${i}`);
    out[id] = s.slice(i + 4, i + 4 + len);
    i += 4 + len;
  }
  return out;
}

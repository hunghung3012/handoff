import { AppError } from '../../shared/errors.js';

/** E7b [1]: loại tệp chat nhận, theo đuôi + vài byte đầu (không tin đuôi hay content-type app gửi). */
export const AUDIO_EXTS = ['m4a', 'mp4', 'aac', 'webm', 'ogg', 'mp3', 'wav'] as const;
export const FILE_EXTS = ['pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt', 'csv', 'dwg', 'dxf', 'zip'] as const;

const startsWith = (b: Buffer, sig: number[] | string, at = 0) => {
  const bytes = typeof sig === 'string' ? Buffer.from(sig, 'latin1') : Buffer.from(sig);
  return b.length >= at + bytes.length && b.subarray(at, at + bytes.length).equals(bytes);
};
const OLE = [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]; // doc / xls / ppt (Office cũ)
const ZIP = [0x50, 0x4b, 0x03, 0x04]; // zip, docx, xlsx, pptx
/** Văn bản: không có byte 0 trong 4 KB đầu. */
const looksText = (b: Buffer) => !b.subarray(0, 4096).includes(0);

const FILE_MAGIC: Record<(typeof FILE_EXTS)[number], (b: Buffer) => boolean> = {
  pdf: (b) => startsWith(b, '%PDF'),
  doc: (b) => startsWith(b, OLE),
  xls: (b) => startsWith(b, OLE),
  ppt: (b) => startsWith(b, OLE),
  docx: (b) => startsWith(b, ZIP),
  xlsx: (b) => startsWith(b, ZIP),
  pptx: (b) => startsWith(b, ZIP),
  zip: (b) => startsWith(b, ZIP),
  dwg: (b) => startsWith(b, 'AC10'),
  txt: looksText,
  csv: looksText,
  dxf: looksText,
};

const AUDIO_MAGIC: Record<(typeof AUDIO_EXTS)[number], (b: Buffer) => boolean> = {
  m4a: (b) => startsWith(b, 'ftyp', 4),
  mp4: (b) => startsWith(b, 'ftyp', 4),
  aac: (b) => b.length > 1 && b[0] === 0xff && (b[1]! & 0xf0) === 0xf0,
  webm: (b) => startsWith(b, [0x1a, 0x45, 0xdf, 0xa3]),
  ogg: (b) => startsWith(b, 'OggS'),
  mp3: (b) => startsWith(b, 'ID3') || (b.length > 1 && b[0] === 0xff && (b[1]! & 0xe0) === 0xe0),
  wav: (b) => startsWith(b, 'RIFF') && startsWith(b, 'WAVE', 8),
};

/** Tên file an toàn để hiện / tải về: bỏ đường dẫn và ký tự điều khiển, tối đa 200 ký tự. */
export function cleanFileName(name: string | undefined): string | undefined {
  // eslint-disable-next-line no-control-regex
  const base = (name ?? '').split(/[\\/]/).pop()!.replace(/[\u0000-\u001f\u007f]/g, '').trim();
  return base ? base.slice(0, 200) : undefined;
}

const extOf = (name: string | undefined) => (name?.match(/\.([A-Za-z0-9]{1,5})$/)?.[1] ?? '').toLowerCase();

/** Đuôi hợp lệ của tệp âm thanh / tài liệu; sai đuôi hoặc nội dung không khớp đuôi → 400. */
export function checkChatFile(kind: 'audio' | 'file', fileName: string | undefined, data: Buffer): string {
  const ext = extOf(fileName);
  if (kind === 'audio') {
    const ok = (AUDIO_EXTS as readonly string[]).includes(ext) && AUDIO_MAGIC[ext as (typeof AUDIO_EXTS)[number]](data);
    if (!ok) throw new AppError('VALIDATION_ERROR', 'Ghi âm phải là m4a, mp4, aac, webm, ogg, mp3 hoặc wav');
    return ext;
  }
  const ok = (FILE_EXTS as readonly string[]).includes(ext) && FILE_MAGIC[ext as (typeof FILE_EXTS)[number]](data);
  if (!ok) throw new AppError('VALIDATION_ERROR', `Tệp phải là ${FILE_EXTS.join(', ')} và đúng nội dung`);
  return ext;
}

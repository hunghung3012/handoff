/**
 * Kiểm tra Cloudinary bằng đúng FileStorage của gateway (ADR-0007), key đọc từ .env.
 *   pnpm smoke:cloudinary [đường dẫn ảnh]
 * Tải 1 ảnh vào handoff/test (authenticated), in public_id, kích thước, URL gốc ký 1 giờ, URL thu nhỏ.
 */
import { readFileSync } from 'node:fs';
import { v2 as cloudinary } from 'cloudinary';
import { loadConfig } from '../src/config.js';
import { createCloudinaryStorage, sha256Hex } from '../src/storage/file-storage.js';

const path = process.argv[2];
if (!path) throw new Error('Cần đường dẫn ảnh: pnpm smoke:cloudinary <ảnh>');
const c = loadConfig();
if (!c.CLOUDINARY_CLOUD_NAME || !c.CLOUDINARY_API_KEY || !c.CLOUDINARY_API_SECRET) {
  throw new Error('Thiếu CLOUDINARY_* trong services/gateway/.env');
}
const files = createCloudinaryStorage({
  cloudName: c.CLOUDINARY_CLOUD_NAME,
  apiKey: c.CLOUDINARY_API_KEY,
  apiSecret: c.CLOUDINARY_API_SECRET,
});
console.log('ping:', (await cloudinary.api.ping()).status);
const data = readFileSync(path);
const f = await files.upload(data, { folder: 'handoff/test', publicId: sha256Hex(data) });
const original = files.originalUrl(f);
console.log(JSON.stringify({ ...f, originalUrl: original.url, expiresAt: original.expiresAt, thumbUrl: files.thumbnailUrl(f).url }, null, 2));

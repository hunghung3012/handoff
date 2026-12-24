import { createHash, randomUUID } from 'node:crypto';
import { v2 as cloudinary, type UploadApiResponse } from 'cloudinary';
import { AppError } from '../shared/errors.js';

/** E7 [2]: loại tài nguyên Cloudinary cho ảnh, âm thanh và tệp. */
export type ResourceType = 'image' | 'video' | 'raw';

/** Kết quả lưu một tệp. */
export interface StoredFile {
  publicId: string;
  version: number;
  width?: number;
  height?: number;
  bytes: number;
  format: string;
  resourceType: ResourceType;
}

export interface SignedUrl {
  url: string;
  /** null = URL ký không hết hạn (vd. ảnh thu nhỏ), chỉ ai có URL mới xem được. */
  expiresAt: string | null;
}

/**
 * Lưu ảnh ngoài server (ADR-0007). Service chỉ biết interface này.
 * Metadata (dự án, phòng, loại, người chụp) nằm ở Postgres bảng photos.
 */
export interface FileStorage {
  /** C5 [4]: đọc ảnh đã kiểm quyền để gửi nội bộ cho assistant. */
  readImage(f: ImageFile): Promise<{ data_b64: string; mime: string }>;
  /** C5 [4]: căn ảnh sau theo kích thước ảnh gốc, không cắt. */
  scaledUrl(f: ImageFile, width: number, height: number): SignedUrl;
  readonly kind: 'cloudinary' | 'fake';
  upload(data: Buffer, opts: { folder: string; publicId: string; resourceType?: ResourceType }): Promise<StoredFile>;
  /** URL ảnh gốc, có hạn (mặc định 1 giờ): cho app xem và cho vision tải về đo. */
  originalUrl(f: { publicId: string; format: string; resourceType?: ResourceType }, expiresInSec?: number): SignedUrl;
  /** Ảnh thu nhỏ (c_fill, 400 px, JPEG): URL ký. */
  thumbnailUrl(f: { publicId: string; version: number }): SignedUrl;
  /** C6 [1]: file Excel/CSV thuộc raw, ảnh cũ mặc định image. */
  delete(publicId: string, resourceType?: ResourceType): Promise<void>;
}

export const sha256Hex = (b: Buffer) => createHash('sha256').update(b).digest('hex');

const ONE_HOUR = 3600;
type ImageFile = Pick<StoredFile, 'publicId' | 'format' | 'version'>;

/** C5 [4]: chỉ chấp nhận dữ liệu ảnh mà assistant hỗ trợ. */
function imageData(data: Buffer) {
  const format = sniffFormat(data);
  if (!['jpg', 'png', 'webp'].includes(format)) throw new AppError('VALIDATION_ERROR', 'Ảnh cần ở dạng JPEG, PNG hoặc WebP');
  return { data_b64: data.toString('base64'), mime: format === 'jpg' ? 'image/jpeg' : 'image/' + format };
}

/** Cloudinary: type "authenticated" → không ai xem được nếu không có URL ký. */
export function createCloudinaryStorage(cfg: { cloudName: string; apiKey: string; apiSecret: string }): FileStorage {
  cloudinary.config({ cloud_name: cfg.cloudName, api_key: cfg.apiKey, api_secret: cfg.apiSecret, secure: true });
  return {
    kind: 'cloudinary',
    async readImage(f) {
      const url = /^hei[cf]$/i.test(f.format)
        ? cloudinary.url(f.publicId, { type: 'authenticated', secure: true, sign_url: true, version: f.version, format: 'jpg' })
        : this.originalUrl(f, 300).url;
      try {
        const res = await fetch(url, { signal: AbortSignal.timeout(30_000) });
        if (!res.ok) throw new AppError('UPSTREAM_ERROR', 'Kho ảnh không trả được ảnh', { status: res.status });
        return imageData(Buffer.from(await res.arrayBuffer()));
      } catch (cause) {
        if (cause instanceof AppError) throw cause;
        // Không trả URL chứa chữ ký trong lỗi mạng.
        throw new AppError('UPSTREAM_ERROR', 'Không tải được ảnh từ kho ảnh', { cause: cause instanceof Error ? cause.name : 'unknown' });
      }
    },
    scaledUrl(f, width, height) {
      const url = cloudinary.url(f.publicId, {
        type: 'authenticated', secure: true, sign_url: true, version: f.version,
        transformation: [{ crop: 'scale', width, height }], format: f.format,
      });
      return { url, expiresAt: null };
    },
    upload(data, { folder, publicId, resourceType = 'image' }) {
      return new Promise((resolve, reject) => {
        const stream = cloudinary.uploader.upload_stream(
          { folder, public_id: publicId, type: 'authenticated', resource_type: resourceType, overwrite: false },
          (err, res?: UploadApiResponse) => {
            if (err || !res) {
              reject(new AppError('UPSTREAM_ERROR', `Cloudinary từ chối ảnh: ${err?.message ?? 'không rõ'}`));
              return;
            }
            resolve({
              publicId: res.public_id,
              version: res.version,
              width: res.width,
              height: res.height,
              bytes: res.bytes,
              format: res.format,
              resourceType,
            });
          },
        );
        stream.end(data);
      });
    },
    originalUrl({ publicId, format, resourceType = 'image' }, expiresInSec = ONE_HOUR) {
      const expiresAt = Math.floor(Date.now() / 1000) + expiresInSec;
      const url = cloudinary.utils.private_download_url(publicId, format, {
        type: 'authenticated',
        resource_type: resourceType,
        expires_at: expiresAt,
      });
      return { url, expiresAt: new Date(expiresAt * 1000).toISOString() };
    },
    thumbnailUrl({ publicId, version }) {
      const url = cloudinary.url(publicId, {
        type: 'authenticated',
        sign_url: true,
        secure: true,
        version,
        transformation: [{ crop: 'fill', width: 400, height: 400, gravity: 'auto' }],
        format: 'jpg',
      });
      return { url, expiresAt: null };
    },
    async delete(publicId, resourceType = 'image') {
      await cloudinary.uploader.destroy(publicId, { type: 'authenticated', resource_type: resourceType, invalidate: true });
    },
  };
}

/** Test/CI hoặc máy chưa cấu hình Cloudinary: giữ ảnh trong RAM, URL dạng fake://. */
export function createFakeStorage(): FileStorage & { files: Map<string, Buffer>; resourceTypes: Map<string, ResourceType> } {
  const files = new Map<string, Buffer>();
  const resourceTypes = new Map<string, ResourceType>();
  return {
    kind: 'fake',
    async readImage(f) {
      const data = files.get(f.publicId);
      if (!data) throw new AppError('NOT_FOUND', 'Không tìm thấy dữ liệu ảnh');
      return imageData(data);
    },
    scaledUrl(f, width, height) {
      return { url: `fake://${f.publicId}?width=${width}&height=${height}`, expiresAt: null };
    },
    files,
    resourceTypes,
    async upload(data, { folder, publicId, resourceType = 'image' }) {
      const id = `${folder}/${publicId}`;
      files.set(id, data);
      resourceTypes.set(id, resourceType);
      return { publicId: id, version: 1, bytes: data.length, format: sniffFormat(data), resourceType };
    },
    originalUrl({ publicId }, expiresInSec = ONE_HOUR) {
      return { url: `fake://${publicId}?sig=${randomUUID()}`, expiresAt: new Date(Date.now() + expiresInSec * 1000).toISOString() };
    },
    thumbnailUrl({ publicId }) {
      return { url: `fake://${publicId}/thumb.jpg`, expiresAt: null };
    },
    async delete(publicId) {
      files.delete(publicId);
      resourceTypes.delete(publicId);
    },
  };
}

/** Định dạng ảnh theo byte đầu file (không tin đuôi file / content-type client gửi). */
export function sniffFormat(b: Buffer): string {
  if (b.toString('ascii', 0, 4) === 'RIFF' && b.toString('ascii', 8, 12) === 'WEBP') return 'webp';
  if (b[0] === 0xff && b[1] === 0xd8) return 'jpg';
  if (b.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))) return 'png';
  if (b.subarray(4, 8).toString() === 'ftyp') return 'heic';
  return 'bin';
}

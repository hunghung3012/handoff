import type { Deps } from '../../deps.js';
import { projectForUser } from '../../shared/access.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { sha256Hex } from '../../storage/file-storage.js';
import type { Photo, PhotoKind } from '../../store/types.js';

/** Loại ảnh người dùng tải lên được. 'preview' do hệ thống tạo (C3, saveGenerated). */
export const PHOTO_KINDS: PhotoKind[] = ['measure', 'survey', 'progress', 'handover', 'payment'];
/** Ảnh thợ chụp (đo, khảo sát, tiến độ). Bàn giao, chuyển khoản: cả hai bên. */
const CONTRACTOR_ONLY: PhotoKind[] = ['measure', 'survey', 'progress'];
const ACCEPTED_FORMATS = new Set(['jpg', 'jpeg', 'png', 'heic', 'heif', 'webp']);

/** Ảnh gắn vào bản ghi, trả cho app. */
export interface PhotoView {
  id: string;
  thumbUrl: string;
  url: string;
  expiresAt: string | null;
}

export interface UploadInput {
  kind: PhotoKind;
  roomId?: string;
  takenAt?: string;
  data: Buffer;
}

/** B2, F1, H1: ảnh dự án. Ảnh ở FileStorage (Cloudinary), metadata ở store, chống trùng theo sha256. */
export function photosService({ store, files }: Deps) {
  async function withUrls(p: Photo) {
    return { ...p, thumbUrl: files.thumbnailUrl(p).url };
  }

  /** Lưu ảnh lên FileStorage + metadata. Trùng nội dung trong dự án → trả ảnh cũ. Quyền kiểm ở nơi gọi. */
  async function store1(projectId: string, uploadedBy: string, input: UploadInput) {
    const sha256 = sha256Hex(input.data);
    const dup = await store.photos.findBySha(projectId, sha256);
    if (dup) return { photo: dup, duplicate: true };

    const f = await files.upload(input.data, { folder: `handoff/projects/${projectId}/${input.kind}`, publicId: sha256 });
    if (!ACCEPTED_FORMATS.has(f.format.toLowerCase())) {
      await files.delete(f.publicId);
      throw new AppError('VALIDATION_ERROR', `Định dạng ảnh '${f.format}' không hỗ trợ`);
    }
    const photo = await store.photos.create({
      projectId,
      ...(input.roomId ? { roomId: input.roomId } : {}),
      kind: input.kind,
      publicId: f.publicId,
      version: f.version,
      ...(f.width ? { width: f.width } : {}),
      ...(f.height ? { height: f.height } : {}),
      bytes: f.bytes,
      format: f.format,
      sha256,
      uploadedBy,
      ...(input.takenAt ? { takenAt: input.takenAt } : {}),
    });
    return { photo, duplicate: false };
  }

  return {
    async upload(user: AuthUser, projectId: string, input: UploadInput) {
      const p = await projectForUser(store, user, projectId);
      if (CONTRACTOR_ONLY.includes(input.kind) && user.uid !== p.contractorId) {
        throw new AppError('FORBIDDEN', `Ảnh '${input.kind}' do thợ chụp`);
      }
      if (input.roomId && !p.rooms.some((r) => r.id === input.roomId)) {
        throw new AppError('NOT_FOUND', 'Không tìm thấy phòng');
      }
      const { photo, duplicate } = await store1(p.id, user.uid, input);
      return { ...(await withUrls(photo)), duplicate };
    },

    /** Ảnh hệ thống tạo ra (C3 trước/sau). Gọi sau khi đã kiểm quyền với dự án. */
    async saveGenerated(projectId: string, uploadedBy: string, input: UploadInput) {
      return (await store1(projectId, uploadedBy, input)).photo;
    },

    withUrls,

    /**
     * Kiểm id ảnh gắn vào bản ghi khác (tiến độ, punch list…): thuộc dự án và đúng loại. Trả id (bỏ trùng, giữ thứ tự).
     */
    async attach(projectId: string, ids: string[], kinds: PhotoKind[]) {
      const out: string[] = [];
      for (const id of ids) {
        if (out.includes(id)) continue;
        const ph = await store.photos.get(id);
        if (!ph || ph.projectId !== projectId) throw new AppError('NOT_FOUND', `Không tìm thấy ảnh ${id} trong dự án`);
        if (!kinds.includes(ph.kind)) {
          throw new AppError('VALIDATION_ERROR', `Ảnh ${id} là ảnh '${ph.kind}', cần ${kinds.join(' | ')}`);
        }
        out.push(id);
      }
      return out;
    },

    /** Ảnh để app hiện: thu nhỏ + gốc (URL ký 1 giờ). Ảnh đã xoá → bỏ qua. */
    async views(ids: string[]) {
      const out: PhotoView[] = [];
      for (const id of ids) {
        const ph = await store.photos.get(id);
        if (!ph) continue;
        const o = files.originalUrl(ph);
        out.push({ id, thumbUrl: files.thumbnailUrl(ph).url, url: o.url, expiresAt: o.expiresAt });
      }
      return out;
    },

    async list(user: AuthUser, projectId: string, filter: { kind?: string; roomId?: string }) {
      const p = await projectForUser(store, user, projectId);
      const all = await store.photos.listByProject(p.id);
      return Promise.all(
        all
          .filter((x) => (!filter.kind || x.kind === filter.kind) && (!filter.roomId || x.roomId === filter.roomId))
          .map(withUrls),
      );
    },

    /** Ảnh gốc: URL có hạn 1 giờ, chỉ thợ chủ / khách đã chấp nhận. */
    async url(user: AuthUser, id: string) {
      const ph = await store.photos.get(id);
      if (!ph) throw new AppError('NOT_FOUND', 'Không tìm thấy ảnh');
      await projectForUser(store, user, ph.projectId);
      const o = files.originalUrl(ph);
      return { url: o.url, expiresAt: o.expiresAt, thumbUrl: files.thumbnailUrl(ph).url };
    },
  };
}

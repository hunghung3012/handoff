import type { Deps } from '../../deps.js';
import { projectForUser } from '../../shared/access.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { sha256Hex } from '../../storage/file-storage.js';
import type { Photo, PhotoKind } from '../../store/types.js';

export const PHOTO_KINDS: PhotoKind[] = ['measure', 'survey', 'progress', 'handover'];
/** Ảnh thợ chụp (đo, khảo sát, tiến độ). Bàn giao: cả hai bên. */
const CONTRACTOR_ONLY: PhotoKind[] = ['measure', 'survey', 'progress'];
const ACCEPTED_FORMATS = new Set(['jpg', 'jpeg', 'png', 'heic', 'heif', 'webp']);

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

  return {
    async upload(user: AuthUser, projectId: string, input: UploadInput) {
      const p = await projectForUser(store, user, projectId);
      if (CONTRACTOR_ONLY.includes(input.kind) && user.uid !== p.contractorId) {
        throw new AppError('FORBIDDEN', `Ảnh '${input.kind}' do thợ chụp`);
      }
      if (input.roomId && !p.rooms.some((r) => r.id === input.roomId)) {
        throw new AppError('NOT_FOUND', 'Không tìm thấy phòng');
      }
      const sha256 = sha256Hex(input.data);
      const dup = await store.photos.findBySha(p.id, sha256);
      if (dup) return { ...(await withUrls(dup)), duplicate: true };

      const f = await files.upload(input.data, { folder: `handoff/projects/${p.id}/${input.kind}`, publicId: sha256 });
      if (!ACCEPTED_FORMATS.has(f.format.toLowerCase())) {
        await files.delete(f.publicId);
        throw new AppError('VALIDATION_ERROR', `Định dạng ảnh '${f.format}' không hỗ trợ`);
      }
      const photo = await store.photos.create({
        projectId: p.id,
        ...(input.roomId ? { roomId: input.roomId } : {}),
        kind: input.kind,
        publicId: f.publicId,
        version: f.version,
        ...(f.width ? { width: f.width } : {}),
        ...(f.height ? { height: f.height } : {}),
        bytes: f.bytes,
        format: f.format,
        sha256,
        uploadedBy: user.uid,
        ...(input.takenAt ? { takenAt: input.takenAt } : {}),
      });
      return { ...(await withUrls(photo)), duplicate: false };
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

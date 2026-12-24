import type { z } from 'zod';
import type { Deps } from '../../deps.js';
import { projectForUser } from '../../shared/access.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { assertTransition, type Transitions } from '../../shared/state-machine.js';
import type { PhotoKind, PreviewStatus, RetexturePreview, Surface } from '../../store/types.js';
import { photosService } from '../photos/photos.service.js';
import type { PreviewBody } from './previews.schema.js';

/** docs/01-requirements/state-machines.md#xem-trước-vật-liệu-preview */
export const PREVIEW_TRANSITIONS: Transitions<PreviewStatus> = {
  processing: ['done', 'failed'],
};

/** Ảnh nguồn được dùng để xem trước: ảnh chụp phòng (không lấy ảnh preview khác). */
export const SOURCE_KINDS: PhotoKind[] = ['measure', 'survey', 'progress', 'handover'];

/** Đường dẫn ảnh mẫu trên gateway (public: ảnh mẫu tổng hợp, không thuộc dự án nào). */
export const textureImagePath = (id: string) => `/v1/retexture/textures/${encodeURIComponent(id)}/image`;

type VisionTexture = {
  id: string;
  name: string;
  surfaces: Surface[];
  category_id?: string | null;
  tile_cm?: number[] | null;
  cover_cm: number;
};

type VisionRetexture = {
  before_jpeg_b64: string;
  after_jpeg_b64: string;
  applied: { surface: Surface; texture_id: string; coverage_pct: number }[];
  mode: string;
  notes?: string[];
};

/** C3: xem trước vật liệu trên ảnh phòng. Vision dán mẫu, gateway lưu ảnh trước/sau lên Cloudinary. */
export function previewsService(deps: Deps) {
  const { store, python, files } = deps;
  const photos = photosService(deps);
  const jobs = new Set<Promise<void>>();

  async function textures() {
    const r = (await python.textures()) as { items: VisionTexture[] };
    return r.items.map((t) => ({
      id: t.id,
      name: t.name,
      surfaces: t.surfaces,
      ...(t.category_id ? { categoryId: t.category_id } : {}),
      ...(t.tile_cm ? { tileCm: t.tile_cm } : {}),
      coverCm: t.cover_cm,
      imageUrl: textureImagePath(t.id),
    }));
  }

  async function withPhotos(v: RetexturePreview) {
    const url = async (id?: string) => {
      if (!id) return null;
      const ph = await store.photos.get(id);
      if (!ph) return null;
      const o = files.originalUrl(ph);
      return { photoId: id, url: o.url, expiresAt: o.expiresAt, thumbUrl: files.thumbnailUrl(ph).url };
    };
    return { ...v, before: await url(v.beforePhotoId), after: await url(v.afterPhotoId) };
  }

  async function run(v: RetexturePreview, photoUrl: string, roomId: string | undefined) {
    try {
      // Thứ tự cố định sàn → tường → trần (jsonb của Postgres không giữ thứ tự khoá).
      const surfaces = Object.fromEntries(SURFACES.filter((s) => v.surfaces[s]).map((s) => [s, v.surfaces[s]]));
      const r = (await python.retexture({ photo: photoUrl, surfaces })) as VisionRetexture;
      const save = (b64: string) =>
        photos.saveGenerated(v.projectId, v.createdBy, {
          kind: 'preview',
          ...(roomId ? { roomId } : {}),
          data: Buffer.from(b64, 'base64'),
        });
      const before = await save(r.before_jpeg_b64);
      const after = await save(r.after_jpeg_b64);
      assertTransition(PREVIEW_TRANSITIONS, v.status, 'done');
      await store.previews.update(v.id, {
        status: 'done',
        beforePhotoId: before.id,
        afterPhotoId: after.id,
        applied: r.applied.map((a) => ({ surface: a.surface, textureId: a.texture_id, coveragePct: a.coverage_pct })),
        notes: r.notes ?? [],
        mode: r.mode,
        finishedAt: new Date().toISOString(),
      });
    } catch (e) {
      await store.previews.update(v.id, { status: 'failed', error: (e as Error).message, finishedAt: new Date().toISOString() });
    }
  }

  async function load(user: AuthUser, id: string) {
    const v = await store.previews.get(id);
    if (!v) throw new AppError('NOT_FOUND', 'Không tìm thấy bản xem trước');
    await projectForUser(store, user, v.projectId);
    return v;
  }

  return {
    jobs,
    textures,

    textureImage: (id: string) => python.textureImage(id),

    /** Thợ hoặc khách của dự án. Trả ngay (202) bản ghi processing; app hỏi lại GET /v1/previews/:id. */
    async create(user: AuthUser, projectId: string, b: z.infer<typeof PreviewBody>) {
      const p = await projectForUser(store, user, projectId);
      const ph = await store.photos.get(b.photoId);
      if (!ph || ph.projectId !== p.id) throw new AppError('NOT_FOUND', 'Không tìm thấy ảnh trong dự án');
      if (!SOURCE_KINDS.includes(ph.kind)) throw new AppError('VALIDATION_ERROR', 'Chọn ảnh chụp phòng, không chọn ảnh xem trước');

      const lib = new Map((await textures()).map((t) => [t.id, t]));
      const surfaces = Object.fromEntries(Object.entries(b.surfaces).filter(([, id]) => id)) as Record<Surface, string>;
      for (const [surface, id] of Object.entries(surfaces) as [Surface, string][]) {
        const t = lib.get(id);
        if (!t) throw new AppError('VALIDATION_ERROR', `Không có mẫu bề mặt '${id}'`);
        if (!t.surfaces.includes(surface)) throw new AppError('VALIDATION_ERROR', `Mẫu ${id} (${t.name}) không dùng cho ${SURFACE_VI[surface]}`);
      }

      const v = await store.previews.create({
        projectId: p.id,
        ...(ph.roomId ? { roomId: ph.roomId } : {}),
        sourcePhotoId: ph.id,
        surfaces,
        status: 'processing',
        applied: [],
        notes: [],
        createdBy: user.uid,
      });
      // Vision tải ảnh gốc qua URL ký có hạn (MoGe CPU lần đầu ~1 phút, ảnh đã đo thì vài giây).
      const job = run(v, files.originalUrl(ph, 30 * 60).url, ph.roomId).finally(() => jobs.delete(job));
      jobs.add(job);
      return withPhotos(v);
    },

    async get(user: AuthUser, id: string) {
      return withPhotos(await load(user, id));
    },

    async list(user: AuthUser, projectId: string, filter: { roomId?: string }) {
      const p = await projectForUser(store, user, projectId);
      const all = (await store.previews.listByProject(p.id))
        .filter((v) => !filter.roomId || v.roomId === filter.roomId)
        .sort((a, b) => b.createdAt.localeCompare(a.createdAt));
      return Promise.all(all.map(withPhotos));
    },
  };
}

const SURFACES: Surface[] = ['floor', 'wall', 'ceiling'];
const SURFACE_VI: Record<Surface, string> = { floor: 'sàn', wall: 'tường', ceiling: 'trần' };

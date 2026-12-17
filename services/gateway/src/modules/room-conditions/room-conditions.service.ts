import { randomUUID } from 'node:crypto';
import type { z } from 'zod';
import type { Deps } from '../../deps.js';
import { ownedProject } from '../../shared/access.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { assertTransition, type Transitions } from '../../shared/state-machine.js';
import type { Project, RoomCondition, RoomConditionPhoto, RoomConditionPhotoStatus } from '../../store/types.js';
import { toWallAssessment } from '../wall-condition/wall-condition.service.js';
import { activePhotos, aggregateFindings, effectiveStatus, progressOf } from './room-conditions.logic.js';
import type { AddPhotosBody, FindingBody } from './room-conditions.schema.js';

/** docs/01-requirements/state-machines.md#ảnh-tình-trạng-phòng-room_condition_photo-b6 */
export const CONDITION_PHOTO_TRANSITIONS: Transitions<RoomConditionPhotoStatus> = {
  processing: ['done', 'failed'],
  failed: ['processing'],
};

export const MAX_PHOTOS_PER_ROOM = 40;
/** Lưới 3 × 3: đủ khoanh vùng, ~3 s/ảnh CPU. */
const GRID = 3;

/**
 * B6: tình trạng khu vực từ ảnh tường. Thợ thêm ảnh khảo sát → hàng đợi chạy vision từng ảnh (CPU, 1 lúc 1 ảnh)
 * → lỗi gộp theo khu vực, thợ tick / bỏ tick, xác nhận → AI dự toán đọc (assistant.service, conditionForAI).
 */
export function roomConditionsService(deps: Deps) {
  const { store, python, files } = deps;
  const jobs = new Set<Promise<void>>();
  /** Hàng đợi tuần tự: model chạy CPU, chạy song song chỉ chậm đều và tốn RAM. */
  let queue: Promise<void> = Promise.resolve();

  function enqueue(id: string) {
    const job = (queue = queue.then(() => run(id))).finally(() => jobs.delete(job));
    jobs.add(job);
  }

  async function run(id: string) {
    const rec = await store.roomConditionPhotos.get(id);
    if (!rec || rec.removedAt || rec.status !== 'processing') return;
    await store.roomConditionPhotos.update(id, { startedAt: new Date().toISOString() });
    try {
      const ph = await store.photos.get(rec.photoId);
      if (!ph) throw new Error('Ảnh không còn trong dự án');
      // Vision tải ảnh gốc qua URL ký có hạn (như C3 xem trước).
      const result = toWallAssessment(await python.wallCondition({ photo: files.originalUrl(ph, 30 * 60).url, grid: GRID }));
      assertTransition(CONDITION_PHOTO_TRANSITIONS, rec.status, 'done');
      await store.roomConditionPhotos.update(id, {
        status: 'done',
        result,
        ...(result.model ? { model: result.model } : {}),
        finishedAt: new Date().toISOString(),
      });
    } catch (e) {
      await store.roomConditionPhotos.update(id, {
        status: 'failed',
        error: (e as Error).message,
        finishedAt: new Date().toISOString(),
      });
    }
  }

  function roomOf(p: Project, roomId: string) {
    const room = p.rooms.find((r) => r.id === roomId);
    if (!room) throw new AppError('NOT_FOUND', 'Không tìm thấy khu vực');
    return room;
  }

  async function conditionOf(projectId: string, roomId: string) {
    return (await store.roomConditions.listByProject(projectId)).find((c) => c.roomId === roomId);
  }

  async function photosOf(projectId: string, roomId: string) {
    return (await store.roomConditionPhotos.listByProject(projectId)).filter((x) => x.roomId === roomId);
  }

  function summary(p: Project, roomId: string, cond: RoomCondition | undefined, photos: RoomConditionPhoto[]) {
    const act = activePhotos(photos);
    const progress = progressOf(photos);
    const findings = aggregateFindings(cond, photos);
    const done = act.filter((x) => x.status === 'done').length;
    return {
      roomId,
      roomName: p.rooms.find((r) => r.id === roomId)?.name ?? roomId,
      photoCount: act.length,
      progress,
      findings,
      confirmedAt: cond?.confirmedAt ?? null,
      /** Có kết quả nhưng chưa xác nhận (hoặc thêm ảnh sau lần xác nhận trước). */
      needsConfirm: !cond?.confirmedAt && done > 0,
    };
  }

  /** Ảnh nhỏ cho thẻ ngoài (tối đa 4, mới trước), có cờ ảnh nào thấy lỗi. */
  async function thumbsOf(act: RoomConditionPhoto[]) {
    const out: { id: string; thumbUrl: string; status: RoomConditionPhotoStatus; hasDefect: boolean }[] = [];
    for (const r of [...act].reverse().slice(0, 4)) {
      const ph = await store.photos.get(r.photoId);
      if (ph) {
        out.push({
          id: r.id,
          thumbUrl: files.thumbnailUrl(ph).url,
          status: effectiveStatus(r).status,
          hasDefect: Boolean(r.result?.findings.length),
        });
      }
    }
    return out;
  }

  async function view(p: Project, roomId: string) {
    const cond = await conditionOf(p.id, roomId);
    const photos = await photosOf(p.id, roomId);
    const act = activePhotos(photos);
    const items = [];
    for (const r of act) {
      const ph = await store.photos.get(r.photoId);
      const eff = effectiveStatus(r);
      const o = ph ? files.originalUrl(ph) : null;
      items.push({
        id: r.id,
        photoId: r.photoId,
        batchId: r.batchId,
        status: eff.status,
        ...(eff.error ? { error: eff.error } : {}),
        thumbUrl: ph ? files.thumbnailUrl(ph).url : null,
        url: o?.url ?? null,
        expiresAt: o?.expiresAt ?? null,
        width: r.result?.width ?? null,
        height: r.result?.height ?? null,
        overall: r.result?.overall ?? [],
        tiles: r.result?.tiles ?? [],
        findings: r.result?.findings ?? [],
        createdAt: r.createdAt,
        finishedAt: r.finishedAt ?? null,
      });
    }
    return { ...summary(p, roomId, cond, photos), thumbs: await thumbsOf(act), photos: items };
  }

  async function load(user: AuthUser, projectId: string, roomId: string) {
    const p = await ownedProject(store, user, projectId);
    roomOf(p, roomId);
    return p;
  }

  async function loadPhoto(user: AuthUser, id: string) {
    const rec = await store.roomConditionPhotos.get(id);
    if (!rec || rec.removedAt) throw new AppError('NOT_FOUND', 'Không tìm thấy ảnh tình trạng');
    const p = await ownedProject(store, user, rec.projectId);
    return { rec, p };
  }

  return {
    jobs,

    /** Thẻ ngoài màn Dự toán: các khu vực đã có ảnh tình trạng. */
    async list(user: AuthUser, projectId: string) {
      const p = await ownedProject(store, user, projectId);
      const conds = await store.roomConditions.listByProject(p.id);
      const photos = await store.roomConditionPhotos.listByProject(p.id);
      const out = [];
      for (const room of p.rooms) {
        const mine = photos.filter((x) => x.roomId === room.id);
        if (!activePhotos(mine).length) continue;
        const cond = conds.find((c) => c.roomId === room.id);
        out.push({ ...summary(p, room.id, cond, mine), thumbs: await thumbsOf(activePhotos(mine)) });
      }
      return out;
    },

    async get(user: AuthUser, projectId: string, roomId: string) {
      return view(await load(user, projectId, roomId), roomId);
    },

    /** Thêm ảnh (đã tải lên kind survey) vào tình trạng khu vực → 1 lượt mới, chạy nền. */
    async addPhotos(user: AuthUser, projectId: string, roomId: string, b: z.infer<typeof AddPhotosBody>) {
      const p = await load(user, projectId, roomId);
      const existing = activePhotos(await photosOf(p.id, roomId));
      const have = new Set(existing.map((x) => x.photoId));
      const ids = [...new Set(b.photoIds)].filter((id) => !have.has(id));
      if (!ids.length) throw new AppError('VALIDATION_ERROR', 'Các ảnh này đã có trong tình trạng khu vực');
      if (existing.length + ids.length > MAX_PHOTOS_PER_ROOM) {
        throw new AppError('VALIDATION_ERROR', `Mỗi khu vực tối đa ${MAX_PHOTOS_PER_ROOM} ảnh tình trạng`);
      }
      for (const id of ids) {
        const ph = await store.photos.get(id);
        if (!ph || ph.projectId !== p.id) throw new AppError('NOT_FOUND', 'Không tìm thấy ảnh trong dự án');
        if (ph.kind !== 'survey') throw new AppError('VALIDATION_ERROR', 'Ảnh tình trạng phải là ảnh khảo sát (kind survey)');
        if (ph.roomId && ph.roomId !== roomId) throw new AppError('VALIDATION_ERROR', 'Ảnh thuộc khu vực khác');
      }

      const now = new Date().toISOString();
      let cond = await conditionOf(p.id, roomId);
      // Ảnh mới chưa ai xem → phải xác nhận lại trước khi AI dùng.
      cond = cond
        ? await store.roomConditions.update(cond.id, { confirmedAt: null, confirmedBy: null, updatedAt: now })
        : await store.roomConditions.create({ projectId: p.id, roomId, uncheckedLabels: [], updatedAt: now });

      const batchId = randomUUID();
      const created: string[] = [];
      for (const id of ids) {
        const ph = (await store.photos.get(id))!;
        if (!ph.roomId) await store.photos.update(ph.id, { roomId });
        const rec = await store.roomConditionPhotos.create({
          projectId: p.id,
          roomId,
          conditionId: cond.id,
          photoId: id,
          batchId,
          status: 'processing',
          createdBy: user.uid,
        });
        created.push(rec.id);
      }
      created.forEach(enqueue);
      return view(p, roomId);
    },

    /** Tick / bỏ tick 1 loại lỗi của khu vực (không làm mất xác nhận: đây chính là thao tác của thợ). */
    async setFinding(user: AuthUser, projectId: string, roomId: string, b: z.infer<typeof FindingBody>) {
      const p = await load(user, projectId, roomId);
      const cond = await conditionOf(p.id, roomId);
      if (!cond) throw new AppError('NOT_FOUND', 'Khu vực chưa có ảnh tình trạng');
      const unchecked = new Set(cond.uncheckedLabels);
      if (b.checked) unchecked.delete(b.label);
      else unchecked.add(b.label);
      await store.roomConditions.update(cond.id, { uncheckedLabels: [...unchecked].sort(), updatedAt: new Date().toISOString() });
      return view(p, roomId);
    },

    async confirm(user: AuthUser, projectId: string, roomId: string) {
      const p = await load(user, projectId, roomId);
      const cond = await conditionOf(p.id, roomId);
      const photos = await photosOf(p.id, roomId);
      if (!cond || !activePhotos(photos).some((x) => x.status === 'done')) {
        throw new AppError('VALIDATION_ERROR', 'Chưa có ảnh nào phân tích xong để xác nhận');
      }
      if (progressOf(photos).running) throw new AppError('CONFLICT', 'Đang phân tích ảnh, chờ xong rồi xác nhận');
      const now = new Date().toISOString();
      await store.roomConditions.update(cond.id, { confirmedAt: now, confirmedBy: user.uid, updatedAt: now });
      return view(p, roomId);
    },

    /** Ảnh lỗi (vision hỏng / bị gián đoạn) → chạy lại, tính là 1 lượt mới để thanh % có nghĩa. */
    async retry(user: AuthUser, id: string) {
      const { rec, p } = await loadPhoto(user, id);
      const from = effectiveStatus(rec).status;
      assertTransition(CONDITION_PHOTO_TRANSITIONS, from, 'processing');
      await store.roomConditionPhotos.update(rec.id, {
        status: 'processing',
        batchId: randomUUID(),
        error: null,
        startedAt: null,
        finishedAt: null,
      });
      enqueue(rec.id);
      return view(p, rec.roomId);
    },

    /** Bỏ 1 ảnh khỏi tình trạng (ảnh sai / mờ). Giữ bản ghi để truy vết. */
    async remove(user: AuthUser, id: string) {
      const { rec, p } = await loadPhoto(user, id);
      await store.roomConditionPhotos.update(rec.id, { removedAt: new Date().toISOString() });
      return view(p, rec.roomId);
    },
  };
}

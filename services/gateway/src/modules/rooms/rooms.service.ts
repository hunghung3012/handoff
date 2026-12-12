import { randomUUID } from 'node:crypto';
import type { z } from 'zod';
import type { Deps } from '../../deps.js';
import { ownedProject, projectForUser } from '../../shared/access.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { assertTransition, type Transitions } from '../../shared/state-machine.js';
import type { Measurement, MeasurementStatus, Opening, Project, Room, RoomAreas, RoomKind } from '../../store/types.js';
import type {
  ConfirmMeasurementBody,
  ManualMeasurementBody,
  PhotoMeasurementBody,
} from './rooms.schema.js';

/** docs/01-requirements/state-machines.md#số-đo-measurement */
export const MEASUREMENT_TRANSITIONS: Transitions<MeasurementStatus> = {
  processing: ['awaiting_confirmation', 'failed'],
  awaiting_confirmation: ['confirmed'],
};

/** Chỉ sửa phòng / đo khi chưa ký hợp đồng (sau đó thay đổi = phát sinh). */
const EDITABLE: Project['status'][] = ['surveying', 'quoted'];

type VisionResult = {
  length_m: number;
  width_m: number;
  height_m: number;
  error_pct: number;
  mode: string;
  scale_how?: string | null;
  notes?: string[];
};

type AreasResult = {
  rooms: {
    floor_m2: string;
    ceiling_m2: string;
    perimeter_m: string;
    wall_gross_m2: string;
    openings_m2: string;
    wall_net_m2: string;
  }[];
};

/** B1 (phòng), B2–B5: số đo phòng. Diện tích do estimator tính, gateway chỉ lưu. */
export function roomsService({ store, python, files }: Deps) {
  /** Job đo đang chạy (để test và tắt server chờ được). */
  const jobs = new Set<Promise<void>>();

  async function editableProject(user: AuthUser, projectId: string) {
    const p = await ownedProject(store, user, projectId);
    if (!EDITABLE.includes(p.status)) {
      throw new AppError('CONFLICT', `Dự án đang '${p.status}': sửa phòng/số đo sau khi ký là phát sinh`);
    }
    return p;
  }

  function roomOf(p: Project, roomId: string) {
    const r = p.rooms.find((x) => x.id === roomId);
    if (!r) throw new AppError('NOT_FOUND', 'Không tìm thấy phòng');
    return r;
  }

  async function loadMeasurement(user: AuthUser, id: string) {
    const m = await store.measurements.get(id);
    if (!m) throw new AppError('NOT_FOUND', 'Không tìm thấy số đo');
    await projectForUser(store, user, m.projectId);
    return m;
  }

  async function runVision(m: Measurement, urls: string[], body: z.infer<typeof PhotoMeasurementBody>) {
    try {
      const r = (await python.measure({
        photos: urls,
        scale: {
          marker_mm: body.scale.markerMm,
          known_length_m: body.scale.knownLengthM,
          known_side: body.scale.knownSide,
        },
      })) as VisionResult;
      const ai = {
        lengthM: String(r.length_m),
        widthM: String(r.width_m),
        heightM: String(r.height_m),
        errorPct: r.error_pct,
        mode: r.mode,
        scaleHow: r.scale_how ?? null,
      };
      assertTransition(MEASUREMENT_TRANSITIONS, m.status, 'awaiting_confirmation');
      await store.measurements.update(m.id, {
        status: 'awaiting_confirmation',
        lengthM: ai.lengthM,
        widthM: ai.widthM,
        heightM: ai.heightM,
        aiResult: ai,
        notes: r.notes ?? [],
      });
    } catch (e) {
      await store.measurements.update(m.id, { status: 'failed', error: (e as Error).message });
    }
  }

  return {
    jobs,

    async listRooms(user: AuthUser, projectId: string) {
      const p = await projectForUser(store, user, projectId);
      const all = await store.measurements.listByProject(p.id);
      return p.rooms.map((r) => {
        const mine = all.filter((m) => m.roomId === r.id).sort((a, b) => a.createdAt.localeCompare(b.createdAt));
        return {
          ...r,
          measurement: mine.find((m) => m.id === r.measurementId) ?? null,
          latest: mine.at(-1) ?? null,
        };
      });
    },

    async addRoom(user: AuthUser, projectId: string, b: { name: string; kind: RoomKind }) {
      const p = await editableProject(user, projectId);
      const room: Room = { id: randomUUID(), name: b.name, kind: b.kind };
      await store.projects.update(p.id, { rooms: [...p.rooms, room] });
      return room;
    },

    async updateRoom(user: AuthUser, projectId: string, roomId: string, b: { name?: string; kind?: RoomKind }) {
      const p = await ownedProject(store, user, projectId);
      roomOf(p, roomId);
      const rooms = p.rooms.map((r) =>
        r.id === roomId ? { ...r, ...(b.name ? { name: b.name } : {}), ...(b.kind ? { kind: b.kind } : {}) } : r,
      );
      await store.projects.update(p.id, { rooms });
      return rooms.find((r) => r.id === roomId)!;
    },

    /** B4 nhập tay: vào thẳng awaiting_confirmation, thợ vẫn phải bấm xác nhận. */
    async addManual(user: AuthUser, projectId: string, roomId: string, b: z.infer<typeof ManualMeasurementBody>) {
      const p = await editableProject(user, projectId);
      roomOf(p, roomId);
      return store.measurements.create({
        projectId: p.id,
        roomId,
        status: 'awaiting_confirmation',
        source: 'manual',
        lengthM: b.lengthM,
        widthM: b.widthM,
        heightM: b.heightM,
        openings: b.openings,
        notes: [],
        createdBy: user.uid,
      });
    },

    /** B2+B3: 2 ảnh → job đo nền (processing) → awaiting_confirmation | failed. Trả ngay (202). */
    async addPhoto(user: AuthUser, projectId: string, roomId: string, b: z.infer<typeof PhotoMeasurementBody>) {
      const p = await editableProject(user, projectId);
      roomOf(p, roomId);
      const photos = [];
      for (const id of b.photoIds) {
        const ph = await store.photos.get(id);
        if (!ph || ph.projectId !== p.id) throw new AppError('NOT_FOUND', `Không tìm thấy ảnh ${id} trong dự án`);
        if (ph.kind !== 'measure') throw new AppError('VALIDATION_ERROR', `Ảnh ${id} không phải ảnh đo (kind=measure)`);
        photos.push(ph);
      }
      // Vision tải ảnh gốc qua URL ký có hạn (đủ cho 1 lần đo CPU ~ vài phút).
      const urls = photos.map((ph) => files.originalUrl(ph, 30 * 60).url);
      const m = await store.measurements.create({
        projectId: p.id,
        roomId,
        status: 'processing',
        source: 'photo',
        photoIds: b.photoIds,
        openings: [],
        notes: [],
        createdBy: user.uid,
      });
      const job = runVision(m, urls, b).finally(() => jobs.delete(job));
      jobs.add(job);
      return m;
    },

    get: loadMeasurement,

    async history(user: AuthUser, projectId: string, roomId: string) {
      const p = await projectForUser(store, user, projectId);
      roomOf(p, roomId);
      return (await store.measurements.listByProject(p.id))
        .filter((m) => m.roomId === roomId)
        .sort((a, b) => a.createdAt.localeCompare(b.createdAt));
    },

    /** B4 + B5: xác nhận (có thể sửa số + nhập cửa) → estimator tính diện tích → confirmed. */
    async confirm(user: AuthUser, id: string, b: z.infer<typeof ConfirmMeasurementBody>) {
      const m = await loadMeasurement(user, id);
      const p = await editableProject(user, m.projectId);
      const room = roomOf(p, m.roomId);
      assertTransition(MEASUREMENT_TRANSITIONS, m.status, 'confirmed');
      const lengthM = b.lengthM ?? m.lengthM!;
      const widthM = b.widthM ?? m.widthM!;
      const heightM = b.heightM ?? m.heightM!;
      const openings: Opening[] = b.openings ?? m.openings;
      const res = (await python.geometryAreas({
        rooms: [
          {
            room: room.name,
            length_m: lengthM,
            width_m: widthM,
            height_m: heightM,
            openings: openings.map((o) => ({ name: o.name, width_m: o.widthM, height_m: o.heightM, count: o.count })),
          },
        ],
      })) as AreasResult;
      const a = res.rooms[0]!;
      const areas: RoomAreas = {
        floorM2: a.floor_m2,
        ceilingM2: a.ceiling_m2,
        perimeterM: a.perimeter_m,
        wallGrossM2: a.wall_gross_m2,
        openingsM2: a.openings_m2,
        wallNetM2: a.wall_net_m2,
      };
      const done = await store.measurements.update(m.id, {
        status: 'confirmed',
        lengthM,
        widthM,
        heightM,
        openings,
        areas,
        confirmedBy: user.uid,
        confirmedAt: new Date().toISOString(),
      });
      const fresh = await store.projects.get(p.id);
      await store.projects.update(p.id, {
        rooms: fresh!.rooms.map((r) => (r.id === room.id ? { ...r, measurementId: m.id } : r)),
      });
      return done;
    },
  };
}

import type { Deps } from '../../deps.js';
import { ownedProject } from '../../shared/access.js';
import type { AuthUser } from '../../shared/auth.js';
import { camelize } from '../../shared/case.js';
import { AppError } from '../../shared/errors.js';
import type { CalcResult, Estimate, RoomAreas, Surface } from '../../store/types.js';
import { catalogService } from '../catalog/catalog.service.js';
import type { CreateEstimateBody } from './estimates.schema.js';

/** Bề mặt → diện tích nào của số đo đã xác nhận (tường = đã trừ cửa). */
const AREA_OF: Record<Surface, keyof RoomAreas> = {
  floor: 'floorM2',
  ceiling: 'ceilingM2',
  wall: 'wallNetM2',
};

/**
 * C2 + D2: thợ chọn công việc cho từng bề mặt của phòng → khối lượng lấy từ số đo ĐÃ XÁC NHẬN →
 * estimator /quote/calc tính tiền → lưu thành dự toán. Gateway không cộng/nhân tiền (ADR-0002).
 */
export function estimatesService(deps: Deps) {
  const { store, python } = deps;
  const catalog = catalogService(deps);

  /** Hạng mục → khối lượng từ số đo đã xác nhận → estimator. Dùng chung cho tính thử và lưu. */
  async function calc(user: AuthUser, projectId: string, body: CreateEstimateBody) {
    const p = await ownedProject(store, user, projectId);
    if (!['surveying', 'quoted'].includes(p.status)) {
      throw new AppError('CONFLICT', `Dự án đang '${p.status}': thay đổi sau khi ký là phát sinh`);
    }
    const seen = new Set<string>();
    const items = [];
    for (const it of body.items) {
      const key = `${it.roomId}:${it.surface}:${it.work}`;
      if (seen.has(key)) throw new AppError('VALIDATION_ERROR', `Trùng hạng mục ${key}`);
      seen.add(key);
      const room = p.rooms.find((r) => r.id === it.roomId);
      if (!room) throw new AppError('NOT_FOUND', `Không tìm thấy phòng ${it.roomId}`);
      const m = room.measurementId ? await store.measurements.get(room.measurementId) : undefined;
      if (!m?.areas) {
        throw new AppError('CONFLICT', `Phòng '${room.name}' chưa có số đo đã xác nhận`);
      }
      items.push({ ...it, roomName: room.name, quantity: m.areas[AREA_OF[it.surface]], measurementId: m.id });
    }
    const calcItems = [];
    for (const it of items) {
      calcItems.push({
        room: it.roomName,
        surface: it.surface,
        work: it.work,
        quantity: it.quantity,
        price_overrides: it.priceOverrides,
        // C1: estimator kiểm vật liệu đúng nhóm / đơn vị và tính tiền; gateway chỉ tra vật liệu thợ nhập.
        materials: await catalog.toEstimatorChoices(user.uid, it.materials),
      });
    }
    const raw = await python.quoteCalc({
      region: p.region,
      items: calcItems,
      markup: {
        overhead_pct: body.markup.overheadPct,
        profit_pct: body.markup.profitPct,
        vat_pct: body.markup.vatPct,
      },
    });
    return { p, items, result: camelize<CalcResult>(raw) };
  }

  return {
    async catalog(user: AuthUser, projectId: string) {
      const p = await ownedProject(store, user, projectId);
      return camelize(await python.catalogWorks(p.region));
    },

    /** Tính thử (không lưu): app hiện chi phí hạng mục + chênh so với trung vị ngay khi chọn vật liệu. */
    async preview(user: AuthUser, projectId: string, body: CreateEstimateBody): Promise<CalcResult> {
      return (await calc(user, projectId, body)).result;
    },

    async create(user: AuthUser, projectId: string, body: CreateEstimateBody): Promise<Estimate> {
      const { p, items, result } = await calc(user, projectId, body);
      return store.estimates.create({ projectId: p.id, items, markup: body.markup, result, createdBy: user.uid });
    },

    async list(user: AuthUser, projectId: string) {
      const p = await ownedProject(store, user, projectId);
      return (await store.estimates.listByProject(p.id)).sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    },

    async get(user: AuthUser, id: string) {
      const e = await store.estimates.get(id);
      if (!e) throw new AppError('NOT_FOUND', 'Không tìm thấy dự toán');
      await ownedProject(store, user, e.projectId);
      return e;
    },
  };
}

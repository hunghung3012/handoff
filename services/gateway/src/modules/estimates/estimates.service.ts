import type { Deps } from '../../deps.js';
import { ownedProject } from '../../shared/access.js';
import type { AuthUser } from '../../shared/auth.js';
import { camelize } from '../../shared/case.js';
import { AppError } from '../../shared/errors.js';
import type { CalcResult, Estimate, RoomAreas, Surface } from '../../store/types.js';
import { catalogService } from '../catalog/catalog.service.js';
import type { z } from 'zod';
import type { CompareEstimatesBody, CreateEstimateBody, WorkItemsQuery } from './estimates.schema.js';

type CompareResult = {
  rows: { key: string; label: string; amounts_vnd: (number | null)[]; details: (string | null)[]; diffs_vnd: (number | null)[] }[];
  totals_vnd: number[];
  total_diffs_vnd: number[];
  total_diff_pcts: (string | null)[];
  cheapest: number;
};

/** Tên vật liệu đã chọn trong 1 dòng dự toán (estimator trả trong resources[].material). */
function materialNames(resources: unknown[]): string | null {
  const names = resources
    .map((r) => (r as { material?: { name?: string } }).material?.name)
    .filter((n): n is string => Boolean(n));
  return names.length ? names.join(', ') : null;
}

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

  /** D2 [2.3]: khối lượng nhập tay hoặc từ số đo. Chỉ gửi kích thước khi dùng cả sàn. */
  async function calc(user: AuthUser, projectId: string, body: CreateEstimateBody) {
    const p = await ownedProject(store, user, projectId);
    if (!['surveying', 'quoted'].includes(p.status)) {
      throw new AppError('CONFLICT', `Dự án đang '${p.status}': thay đổi sau khi ký là phát sinh`);
    }
    const items: (Estimate['items'][number] & { dims?: { length_m: string; width_m: string } })[] = [];
    for (const it of body.items) {
      const room = p.rooms.find((r) => r.id === it.roomId);
      if (it.roomId && !room) throw new AppError('NOT_FOUND', `Không tìm thấy phòng ${it.roomId}`);
      if (it.quantity !== undefined) {
        items.push({ ...it, roomName: room?.name ?? 'Việc chung', quantity: it.quantity, quantitySource: 'manual' });
        continue;
      }
      if (!room || it.surface === 'other') throw new AppError('VALIDATION_ERROR', 'Cần nhập khối lượng');
      const m = room.measurementId ? await store.measurements.get(room.measurementId) : undefined;
      if (!m?.areas) {
        throw new AppError('CONFLICT', `Phòng '${room.name}' chưa có số đo đã xác nhận`);
      }
      items.push({
        ...it,
        roomName: room.name,
        quantity: m.areas[AREA_OF[it.surface]],
        quantitySource: 'measured',
        measurementId: m.id,
        // D3: sàn chữ nhật D × R → estimator tính số viên gạch theo sơ đồ cắt khi gạch đã chọn có kích thước.
        dims: m.lengthM && m.widthM ? { length_m: m.lengthM, width_m: m.widthM } : undefined,
      });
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
        materials: await catalog.toEstimatorChoices(user.uid, it.materials ?? {}),
        ...(it.surface === 'floor' && it.dims ? { room_dims: it.dims } : {}),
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
    const result = camelize<CalcResult>(raw);
    // Estimator trả đúng thứ tự, cùng normCode cho khóa cũ và mã TT38.
    if (result.lines.length !== items.length) throw new AppError('UPSTREAM_ERROR', 'Thiếu dòng dự toán');
    const seen = new Set<string>();
    for (const [i, line] of result.lines.entries()) {
      const it = items[i]!;
      const key = `${it.roomId ?? 'chung'}:${it.surface}:${line.normCode}`;
      if (seen.has(key)) throw new AppError('VALIDATION_ERROR', `Trùng hạng mục ${key}`);
      seen.add(key);
    }
    return { p, items: items.map(({ dims: _d, ...rest }) => rest), result };
  }

  return {
    /** C2 [2.3]: vùng giá do gateway chọn, không nhận từ query. */
    async workItems(user: AuthUser, projectId: string, filters: z.infer<typeof WorkItemsQuery>) {
      const p = await ownedProject(store, user, projectId);
      const query = new URLSearchParams({ region: p.region });
      for (const [key, value] of Object.entries(filters)) {
        if (value !== undefined) query.set(key, String(value));
      }
      return camelize(await python.catalogWorkItems(query.toString()));
    },

    /** C2 [2.3]: chi tiết từng vật tư, công và máy. */
    async workItem(user: AuthUser, projectId: string, code: string) {
      const p = await ownedProject(store, user, projectId);
      return camelize(await python.catalogWorkItem(p.region, code));
    },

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
      return store.estimates.create({
        projectId: p.id,
        ...(body.name ? { name: body.name } : {}),
        items,
        markup: body.markup,
        result,
        createdBy: user.uid,
      });
    },

    async list(user: AuthUser, projectId: string) {
      const p = await ownedProject(store, user, projectId);
      return (await store.estimates.listByProject(p.id)).sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    },

    /** C4: đặt tên phương án (dự toán đã lưu là bất biến, chỉ đổi tên). */
    async rename(user: AuthUser, id: string, name: string) {
      const e = await this.get(user, id);
      return store.estimates.update(e.id, { name });
    },

    /**
     * C4: so phương án theo từng dòng (phòng · bề mặt · công việc) + tổng ở cùng mức giá. Chênh tiền do estimator tính.
     */
    async compare(user: AuthUser, projectId: string, body: z.infer<typeof CompareEstimatesBody>) {
      const p = await ownedProject(store, user, projectId);
      if (new Set(body.estimateIds).size !== body.estimateIds.length) {
        throw new AppError('VALIDATION_ERROR', 'Chọn các phương án khác nhau');
      }
      const ests: Estimate[] = [];
      for (const id of body.estimateIds) {
        const e = await store.estimates.get(id);
        if (!e || e.projectId !== p.id) throw new AppError('NOT_FOUND', `Không tìm thấy dự toán ${id} trong dự án`);
        ests.push(e);
      }
      const t = body.tier;
      // C2 [2.3]: nếu hai phương án dùng hai cách gọi cùng định mức, ưu tiên khóa cũ.
      const aliases = new Map<string, string>();
      for (const e of ests) for (const l of e.result.lines) {
        if (l.work !== l.normCode) aliases.set(`${l.surface}|${l.normCode}`, l.work);
      }
      const name = (e: Estimate, i: number) => e.name ?? `Phương án ${i + 1}`;
      const r = (await python.estimatesCompare({
        options: ests.map((e, i) => ({
          name: name(e, i),
          total_vnd: e.result.totals.total[t],
          lines: e.result.lines.map((l) => ({
            key: [l.room, l.surface, aliases.get(`${l.surface}|${l.normCode}`) ?? l.work].join('|'),
            label: `${l.room} · ${l.label ?? l.normName}`,
            amount_vnd: l.directCost[t],
            detail: materialNames(l.resources),
          })),
        })),
      })) as CompareResult;
      return {
        tier: t,
        options: ests.map((e, i) => ({
          id: e.id, name: name(e, i), createdAt: e.createdAt, stalePrices: e.result.stalePrices, period: e.result.period,
        })),
        ...camelize<object>(r),
      };
    },

    async get(user: AuthUser, id: string) {
      const e = await store.estimates.get(id);
      if (!e) throw new AppError('NOT_FOUND', 'Không tìm thấy dự toán');
      await ownedProject(store, user, e.projectId);
      return e;
    },
  };
}

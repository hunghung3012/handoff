import { randomUUID } from 'node:crypto';
import type { Deps } from '../../deps.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { regionOf } from '../../shared/region.js';
import { toPlace } from '../../geo/place.js';
import type { ContractorProfile, Estimate, Project, Quote } from '../../store/types.js';
import type { CreateProjectBody, UpdateProjectBody } from './projects.schema.js';

/** B1 [2.2]: giá theo địa chỉ hoặc thợ chọn thủ công, không sửa snapshot cũ. */
export function projectsService({ store, python }: Deps) {
  async function pricing(uid: string, address: string, region?: string) {
    if (region) {
      const { items } = await python.catalogRegions() as { items: { id: string }[] };
      if (!items.some((r) => r.id === region)) throw new AppError('VALIDATION_ERROR', 'Khu vực chưa có bảng giá');
      return { region, regionSource: 'manual' as const };
    }
    const profile = await store.contractors.get(uid);
    return { region: regionOf(address, profile?.priceRegion), regionSource: 'address' as const };
  }
  return {
    async create(contractorId: string, body: CreateProjectBody) {
      const client = await store.clients.get(body.clientId);
      if (!client || client.contractorId !== contractorId) {
        throw new AppError('NOT_FOUND', 'Không tìm thấy khách hàng');
      }
      const project = await store.projects.create({
        contractorId,
        clientId: client.id,
        name: body.name,
        address: body.address,
        ...(body.location ? { location: toPlace(body.location) } : {}),
        ...await pricing(contractorId, body.address, body.region),
        status: 'surveying',
        rooms: body.rooms.map((r) => ({ id: randomUUID(), name: r.name, kind: r.kind })),
      });
      const invite = await store.invites.create({
        projectId: project.id,
        contractorId,
        clientId: client.id,
        ...(client.phoneE164 ? { phoneE164: client.phoneE164 } : {}),
        ...(client.emailLower ? { emailLower: client.emailLower } : {}),
        status: 'pending',
      });
      return { project, invite };
    },

    /** B1 [2.2]: chỉ tính lại khi chọn tự động hoặc đổi địa chỉ trong chế độ tự động. */
    async update(user: AuthUser, id: string, body: UpdateProjectBody) {
      const p = await store.projects.get(id);
      if (!p || p.contractorId !== user.uid) throw new AppError('NOT_FOUND', 'Không tìm thấy dự án');
      return store.projects.update(p.id, {
        ...(body.region || body.regionSource || (body.address && p.regionSource === 'address')
          ? await pricing(user.uid, body.address ?? p.address, body.region) : {}),
        ...(body.name ? { name: body.name } : {}),
        ...(body.address ? { address: body.address } : {}),
        ...(body.location ? { location: toPlace(body.location) } : {}),
      });
    },

    /**
     * Danh sách dự án + tóm tắt cho thẻ dự án (giao diện app cũ): tên người bên kia và giá trị.
     * Giá trị chỉ CHỌN số estimator đã tính (luật 1): HĐ hiện tại → báo giá mới nhất → dự toán mới nhất (mức trung vị).
     * Khách không thấy báo giá nháp và dự toán.
     */
    async list(user: AuthUser): Promise<ProjectSummary[]> {
      const isContractor = user.role === 'contractor';
      const projects = isContractor
        ? await store.projects.listByContractor(user.uid)
        : await store.projects.listByClientUid(user.uid);
      const clients = isContractor ? new Map((await store.clients.listByContractor(user.uid)).map((c) => [c.id, c])) : undefined;
      const contractors = new Map<string, Promise<ContractorProfile | undefined>>();
      return Promise.all(
        projects.map(async (p) => {
          const [quotes, estimates] = await Promise.all([
            store.quotes.listByProject(p.id),
            isContractor ? store.estimates.listByProject(p.id) : Promise.resolve([]),
          ]);
          const value = projectValue(p, quotes, estimates, isContractor);
          let counterpartName: string | undefined;
          if (clients) counterpartName = clients.get(p.clientId)?.name;
          else {
            if (!contractors.has(p.contractorId)) contractors.set(p.contractorId, store.contractors.get(p.contractorId));
            const c = await contractors.get(p.contractorId);
            counterpartName = c?.companyName || c?.displayName;
          }
          return { ...p, counterpartName, valueVnd: value?.vnd, valueSource: value?.source };
        }),
      );
    },

    /** Thợ chủ dự án hoặc khách ĐÃ chấp nhận lời mời mới xem được. */
    async getForUser(user: AuthUser, id: string): Promise<Project> {
      const p = await store.projects.get(id);
      const allowed = p && (p.contractorId === user.uid || (p.clientUid && p.clientUid === user.uid));
      if (!p || !allowed) throw new AppError('NOT_FOUND', 'Không tìm thấy dự án');
      return p;
    },
  };
}

export type ProjectSummary = Project & {
  /** Thợ xem: tên khách trong danh bạ. Khách xem: tên đơn vị / tên thợ. */
  counterpartName?: string;
  valueVnd?: number;
  valueSource?: 'contract' | 'quote' | 'estimate';
};

const newest = <T extends { createdAt: string }>(xs: T[]) =>
  xs.reduce<T | undefined>((a, b) => (!a || b.createdAt > a.createdAt ? b : a), undefined);

/** Giá trị hiển thị trên thẻ dự án (chọn số estimator đã tính, không tính lại). */
export function projectValue(p: Project, quotes: Quote[], estimates: Estimate[], isContractor: boolean) {
  if (p.contract) return { vnd: p.contract.totalVnd ?? p.contract.amountVnd, source: 'contract' as const };
  const visible = quotes.filter((q) => q.status !== 'superseded' && (isContractor || q.status !== 'draft'));
  const q = visible.reduce<Quote | undefined>((a, b) => (!a || b.version > a.version ? b : a), undefined);
  if (q) return { vnd: q.amountVnd, source: 'quote' as const };
  const e = isContractor ? newest(estimates) : undefined;
  if (e) return { vnd: e.result.totals.total.median, source: 'estimate' as const };
  return undefined;
}

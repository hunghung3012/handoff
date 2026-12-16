import { randomUUID } from 'node:crypto';
import type { Deps } from '../../deps.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { toPlace } from '../../geo/place.js';
import type { Project } from '../../store/types.js';
import type { CreateProjectBody, UpdateProjectBody } from './projects.schema.js';

const DEFAULT_REGION = 'ha-noi';

/** B1: thợ tạo dự án. Tạo dự án = tạo lời mời pending cho khách (ADR-0003). */
export function projectsService({ store }: Deps) {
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
        region: body.region ?? (await store.contractors.get(contractorId))?.priceRegion ?? DEFAULT_REGION,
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

    /** Thợ sửa tên / địa chỉ / vị trí bản đồ. */
    async update(user: AuthUser, id: string, body: UpdateProjectBody) {
      const p = await store.projects.get(id);
      if (!p || p.contractorId !== user.uid) throw new AppError('NOT_FOUND', 'Không tìm thấy dự án');
      return store.projects.update(p.id, {
        ...(body.name ? { name: body.name } : {}),
        ...(body.address ? { address: body.address } : {}),
        ...(body.location ? { location: toPlace(body.location) } : {}),
      });
    },

    async list(user: AuthUser) {
      return user.role === 'contractor'
        ? store.projects.listByContractor(user.uid)
        : store.projects.listByClientUid(user.uid);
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

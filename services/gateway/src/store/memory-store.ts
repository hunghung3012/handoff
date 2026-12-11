import { randomUUID } from 'node:crypto';
import { AppError } from '../shared/errors.js';
import type { Store } from './store.js';
import type { Client, Invite, Project } from './types.js';

function table<T extends { id: string; createdAt: string }>() {
  const rows = new Map<string, T>();
  return {
    rows,
    async create(data: Omit<T, 'id' | 'createdAt'>): Promise<T> {
      const row = { ...data, id: randomUUID(), createdAt: new Date().toISOString() } as T;
      rows.set(row.id, row);
      return row;
    },
    async get(id: string) {
      return rows.get(id);
    },
    async update(id: string, patch: Partial<T>): Promise<T> {
      const cur = rows.get(id);
      if (!cur) throw new AppError('NOT_FOUND', 'Không tìm thấy');
      const next = { ...cur, ...patch, id };
      rows.set(id, next);
      return next;
    },
    all: () => [...rows.values()],
  };
}

/** STORAGE_MODE=memory: chạy không cần Firebase. Dữ liệu mất khi tắt server. */
export function createMemoryStore(): Store {
  const clients = table<Client>();
  const projects = table<Project>();
  const invites = table<Invite>();
  return {
    clients: {
      ...clients,
      listByContractor: async (cid) => clients.all().filter((c) => c.contractorId === cid),
      findByIdentity: async (cid, phone, email) =>
        clients
          .all()
          .find(
            (c) =>
              c.contractorId === cid &&
              ((phone && c.phoneE164 === phone) || (email && c.emailLower === email)),
          ),
    },
    projects: {
      ...projects,
      listByContractor: async (cid) => projects.all().filter((p) => p.contractorId === cid),
      listByClientUid: async (uid) => projects.all().filter((p) => p.clientUid === uid),
    },
    invites: {
      ...invites,
      listByProject: async (pid) => invites.all().filter((i) => i.projectId === pid),
      listByIdentity: async (phone, email) =>
        invites
          .all()
          .filter((i) => (phone && i.phoneE164 === phone) || (email && i.emailLower === email)),
    },
  };
}

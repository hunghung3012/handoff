import { mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { dirname } from 'node:path';
import { randomUUID } from 'node:crypto';
import { AppError } from '../shared/errors.js';
import { migrateProjectRegion } from '../shared/region.js';
import { MARKET_RECENT_MAX, type StatusGuard, type Store } from './store.js';
import type {
  AppUser,
  ChangeOrder,
  ChatAttachment,
  ChatConversation,
  ChatMessage,
  Client,
  ContractorMaterial,
  ContractorProfile,
  Estimate,
  Invite,
  MarketSearch,
  Measurement,
  MaterialImport,
  MaterialImportFile,
  MaterialPriceEntry,
  Photo,
  Milestone,
  ProgressUpdate,
  Project,
  PunchItem,
  Quote,
  RetexturePreview,
  RoomCondition,
  RoomConditionPhoto,
  AssistantConversation,
  BankTransaction,
  Review,
  SavedShop,
  Schedule,
  ScheduleTask,
  TransferRequest,
  WarrantyClaim,
} from './types.js';

type Row = { id: string; createdAt: string };
type Db = Record<string, Map<string, Row>>;

function table<T extends Row>(db: Db, name: string, save: () => void) {
  const rows = (db[name] ??= new Map()) as Map<string, T>;
  return {
    async create(data: Omit<T, 'id' | 'createdAt'>): Promise<T> {
      const row = { ...data, id: randomUUID(), createdAt: new Date().toISOString() } as T;
      rows.set(row.id, row);
      save();
      return structuredClone(row);
    },
    async get(id: string) {
      const r = rows.get(id);
      return r && structuredClone(r);
    },
    async update(id: string, patch: Partial<T>): Promise<T> {
      const cur = rows.get(id);
      if (!cur) throw new AppError('NOT_FOUND', 'Không tìm thấy');
      const next = { ...cur, ...patch, id };
      rows.set(id, next);
      save();
      return structuredClone(next);
    },
    all: () => [...rows.values()].map((r) => structuredClone(r)),
  };
}

function loadDb(file: string | undefined): Db {
  const db: Db = {};
  if (!file) return db;
  let raw: string;
  try {
    raw = readFileSync(file, 'utf8');
  } catch {
    return db; // chưa có file: bắt đầu rỗng
  }
  const json = JSON.parse(raw) as Record<string, Row[]>;
  for (const p of json.projects ?? []) migrateProjectRegion(p as Project);
  for (const [name, rows] of Object.entries(json)) db[name] = new Map(rows.map((r) => [r.id, r]));
  return db;
}

/** Ghi cả DB ra JSON. Ghi file tạm rồi rename để tắt ngang không làm hỏng file. */
function saver(db: Db, file: string | undefined) {
  if (!file) return () => {};
  mkdirSync(dirname(file), { recursive: true });
  return () => {
    const json = Object.fromEntries(Object.entries(db).map(([k, m]) => [k, [...m.values()]]));
    const tmp = `${file}.tmp`;
    writeFileSync(tmp, JSON.stringify(json, null, 1), 'utf8');
    renameSync(tmp, file);
  };
}

/** Bảng có khoá do ngoài đặt (uid): get + upsert (giữ createdAt). */
function keyedTable<T extends { id: string; createdAt: string; updatedAt: string }>(db: Db, name: string, save: () => void) {
  const rows = (db[name] ??= new Map()) as unknown as Map<string, T>;
  return {
    async get(id: string) {
      const r = rows.get(id);
      return r && structuredClone(r);
    },
    async upsert(id: string, data: Omit<T, 'id' | 'createdAt' | 'updatedAt'>): Promise<T> {
      const now = new Date().toISOString();
      const row = { ...data, id, createdAt: rows.get(id)?.createdAt ?? now, updatedAt: now } as T;
      rows.set(id, row);
      save();
      return structuredClone(row);
    },
  };
}

/**
 * STORAGE_MODE=memory: dữ liệu trong RAM, mất khi tắt server (dùng cho test).
 * STORAGE_MODE=file: như memory nhưng ghi ra JSON (DATA_FILE) sau mỗi lần sửa, mở lại server vẫn còn.
 */
export function createMemoryStore(file?: string): Store {
  const db = loadDb(file);
  const save = saver(db, file);
  const clients = table<Client>(db, 'clients', save);
  const projects = table<Project>(db, 'projects', save);
  const invites = table<Invite>(db, 'invites', save);
  const materials = table<ContractorMaterial>(db, 'contractorMaterials', save);
  const priceHistory = table<MaterialPriceEntry>(db, 'materialPriceHistory', save);
  const conversations = table<ChatConversation>(db, 'chatConversations', save);
  const messages = table<ChatMessage>(db, 'chatMessages', save);
  const attachments = table<ChatAttachment>(db, 'chatAttachments', save);
  let messageSeq = messages.all().reduce((max, m) => Math.max(max, m.seq), 0);
  const keyed = <T extends { id: string; createdAt: string; updatedAt: string }>(name: string) => keyedTable<T>(db, name, save);
  const scoped = <T extends Row & { projectId: string }>(name: string) => {
    const t = table<T>(db, name, save);
    return { ...t, listByProject: async (pid: string) => t.all().filter((r) => r.projectId === pid) };
  };
  const changeOrders = scoped<ChangeOrder>('changeOrders');
  const schedules = (db.schedules ??= new Map()) as Map<string, Omit<Schedule, 'tasks'>>;
  const scheduleTasks = (db.scheduleTasks ??= new Map()) as Map<string, ScheduleTask>;
  /** F1 [3]: không await giữa lúc đọc trạng thái và ghi vào Map. */
  function guard<T extends Row & { status: string }>(name: string): StatusGuard<T> {
    const rows = table<T>(db, name, save);
    return {
      async updateIfStatus(id, expected, patch, onConflict = 'reject') {
        const current = db[name]?.get(id) as T | undefined;
        if (current?.status === expected) return rows.update(id, patch as Partial<T>);
        if (onConflict !== 'reload') throw new AppError('INVALID_TRANSITION', 'Trạng thái đã thay đổi, hãy tải lại');
        if (!current) throw new AppError('NOT_FOUND', 'Không tìm thấy');
        return structuredClone(current);
      },
    };
  }
  return {
    clients: {
      ...clients,
      listByContractor: async (cid) => clients.all().filter((c) => c.contractorId === cid),
      listByLinkedUid: async (uid) => clients.all().filter((c) => c.linkedUid === uid),
      findByIdentity: async (cid, phone, email) =>
        clients
          .all()
          .find(
            (c) =>
              c.contractorId === cid &&
              ((phone && c.phoneE164 === phone) || (email && c.emailLower === email)),
          ),
      async remove(id) {
        db.clients?.delete(id);
        save();
      },
    },
    chatConversations: {
      get: conversations.get,
      async getByClientId(id) { return conversations.all().find((c) => c.clientId === id); },
      async create(c) {
        if (conversations.all().some((x) => x.clientId === c.clientId)) throw new AppError('CONFLICT', 'Cuộc chat đã tồn tại');
        return conversations.create(c);
      },
      update: conversations.update,
      async listByContractor(id) { return conversations.all().filter((c) => c.contractorId === id); },
      async listByClientIds(ids) { return conversations.all().filter((c) => ids.includes(c.clientId)); },
    },
    chatMessages: {
      async create(m) {
        if (messages.all().some((x) => x.conversationId === m.conversationId && x.senderUid === m.senderUid && x.clientMsgId === m.clientMsgId)) {
          throw new AppError('CONFLICT', 'Tin nhắn đã tồn tại');
        }
        // table cấp id và thời gian, bộ đếm tăng trên toàn bộ store như bigserial.
        return messages.create({ ...m, seq: ++messageSeq } as ChatMessage);
      },
      get: messages.get,
      async findByClientMsgId(cid, uid, id) {
        return messages.all().find((m) => m.conversationId === cid && m.senderUid === uid && m.clientMsgId === id);
      },
      async page(cid, { before, after, limit }) {
        const rows = messages.all().filter((m) => m.conversationId === cid &&
          (before === undefined || m.seq < before) && (after === undefined || m.seq > after)).sort((a, b) => a.seq - b.seq);
        return after === undefined ? rows.slice(Math.max(0, rows.length - limit)) : rows.slice(0, limit);
      },
      async countUnread(cid, uid, seq) { return messages.all().filter((m) => m.conversationId === cid && m.senderUid !== uid && m.seq > seq).length; },
      async last(cid) { return messages.all().filter((m) => m.conversationId === cid).sort((a, b) => b.seq - a.seq)[0]; },
    },
    chatAttachments: {
      create: attachments.create,
      get: attachments.get,
      async listByMessageIds(ids) { return attachments.all().filter((a) => a.messageId !== undefined && ids.includes(a.messageId)); },
      async setMessage(ids, messageId) {
        for (const id of ids) if (await attachments.get(id)) await attachments.update(id, { messageId });
      },
    },
    projects: {
      ...projects,
      ...guard<Project>('projects'),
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
    contractorMaterials: {
      ...materials,
      listByContractor: async (cid) => materials.all().filter((m) => m.contractorId === cid),
      async remove(id) {
        db.contractorMaterials?.delete(id);
        // Như ON DELETE CASCADE của Postgres.
        for (const e of priceHistory.all()) if (e.materialId === id) db.materialPriceHistory?.delete(e.id);
        save();
      },
    },
    materialPriceHistory: {
      create: priceHistory.create,
      listByMaterial: async (mid) => priceHistory.all().filter((e) => e.materialId === mid),
    },
    measurements: scoped<Measurement>('measurements'),
    estimates: scoped<Estimate>('estimates'),
    quotes: { ...scoped<Quote>('quotes'), ...guard<Quote>('quotes') },
    milestones: { ...scoped<Milestone>('milestones'), ...guard<Milestone>('milestones') },
    progressUpdates: scoped<ProgressUpdate>('progressUpdates'),
    /** F1 [6]: so phiên bản và ghi đồng bộ, không để lọt lịch dở giữa các lần await. */
    schedules: {
      async get(projectId) {
        const row = [...schedules.values()].find((s) => s.projectId === projectId);
        if (!row) return undefined;
        const tasks = [...scheduleTasks.values()].filter((t) => t.scheduleId === row.id).sort((a, b) => a.sort - b.sort);
        return structuredClone({ ...row, tasks });
      },
      async locateTask(id) {
        const task = scheduleTasks.get(id);
        const schedule = task && schedules.get(task.scheduleId);
        return schedule && { projectId: schedule.projectId, revision: schedule.revision };
      },
      async save(next, previous) {
        const current = [...schedules.values()].find((s) => s.projectId === next.projectId);
        if (current?.revision !== previous?.revision) throw new AppError('CONFLICT', 'Lịch đã thay đổi, hãy tải lại');
        const { tasks, ...row } = structuredClone(next);
        schedules.set(row.id, row);
        for (const t of previous?.tasks ?? []) scheduleTasks.delete(t.id);
        for (const t of tasks) scheduleTasks.set(t.id, t);
        try {
          save();
        } catch (error) {
          schedules.delete(row.id);
          if (current) schedules.set(current.id, current);
          for (const t of tasks) scheduleTasks.delete(t.id);
          for (const t of previous?.tasks ?? []) scheduleTasks.set(t.id, t);
          throw error;
        }
      },
    },
    changeOrders: {
      ...changeOrders,
      ...guard<ChangeOrder>('changeOrders'),
      /** G4 [2]: kiểm tra và ghi liền nhau, không nhường lượt giữa hai thao tác. */
      async updateDraft(id, patch) {
        const current = db.changeOrders?.get(id) as ChangeOrder | undefined;
        if (current?.status !== 'draft') throw new AppError('INVALID_TRANSITION', 'Phát sinh không còn là nháp');
        return changeOrders.update(id, patch);
      },
    },
    punchItems: scoped<PunchItem>('punchItems'),
    previews: scoped<RetexturePreview>('previews'),
    roomConditions: scoped<RoomCondition>('roomConditions'),
    roomConditionPhotos: scoped<RoomConditionPhoto>('roomConditionPhotos'),
    warrantyClaims: scoped<WarrantyClaim>('warrantyClaims'),
    assistantConversations: scoped<AssistantConversation>('assistantConversations'),
    reviews: (() => {
      const s = scoped<Review>('reviews');
      return { ...s, listByContractor: async (cid: string) => s.all().filter((r) => r.contractorId === cid) };
    })(),
    photos: (() => {
      const s = scoped<Photo>('photos');
      return {
        ...s,
        findBySha: async (pid: string, sha: string) =>
          (await s.listByProject(pid)).find((p) => p.sha256 === sha),
      };
    })(),
    users: keyed<AppUser>('users'),
    contractors: (() => {
      const rows = (db.contractors ??= new Map()) as Map<string, ContractorProfile>;
      return {
        async get(uid: string) {
          const r = rows.get(uid);
          return r && structuredClone(r);
        },
        async upsert(uid: string, data: Omit<ContractorProfile, 'id' | 'createdAt' | 'updatedAt'>) {
          const now = new Date().toISOString();
          const row: ContractorProfile = { ...data, id: uid, createdAt: rows.get(uid)?.createdAt ?? now, updatedAt: now };
          rows.set(uid, row);
          save();
          return structuredClone(row);
        },
      };
    })(),
    savedShops: (() => {
      const t = table<SavedShop>(db, 'savedShops', save);
      return {
        get: t.get,
        update: t.update,
        listByContractor: async (cid: string) => t.all().filter((x) => x.contractorId === cid),
        async upsert(data: Omit<SavedShop, 'id' | 'createdAt' | 'updatedAt'>) {
          const old = t.all().find((x) => x.contractorId === data.contractorId && x.placeKey === data.placeKey);
          if (!old) return t.create(data);
          const { note, ...snapshot } = data;
          return t.update(old.id, { ...snapshot, ...(note !== undefined ? { note } : {}), updatedAt: new Date().toISOString() });
        },
        async remove(id: string) {
          db.savedShops?.delete(id);
          save();
        },
      };
    })(),
    marketSearches: (() => {
      table<MarketSearch & Row>(db, 'marketSearches', save);
      const rows = db.marketSearches! as Map<string, MarketSearch & Row>;
      const mine = (uid: string) =>
        [...rows.values()].reverse().filter((x) => x.contractorId === uid).sort((a, b) => b.searchedAt.localeCompare(a.searchedAt));
      return {
        async record(contractorId: string, query: string, searchedAt: string) {
          for (const x of mine(contractorId)) if (x.query.toLowerCase() === query.toLowerCase()) rows.delete(x.id);
          const id = randomUUID();
          rows.set(id, { id, contractorId, query, searchedAt, createdAt: searchedAt });
          for (const x of mine(contractorId).slice(MARKET_RECENT_MAX)) rows.delete(x.id);
          save();
        },
        listRecent: async (contractorId: string) => structuredClone(mine(contractorId)),
      };
    })(),
    /** C6 [1]: nâng dữ liệu JSON cũ một lần, như migration 0030. */
    materialImportFiles: (() => {
      const t = table<MaterialImportFile>(db, 'materialImportFiles', save);
      const rows = db.materialImportFiles! as Map<string, MaterialImportFile>;
      const migrated = new Set([...rows.values()].map((f) => f.importId));
      const before = rows.size;
      for (const m of (db.materialImports?.values() ?? []) as Iterable<MaterialImport>) {
        if (!m.document || migrated.has(m.id)) continue;
        const file: MaterialImportFile = {
          id: randomUUID(), importId: m.id, position: 0, name: m.filename,
          status: 'ready', document: m.document, createdAt: m.createdAt,
        };
        rows.set(file.id, file);
      }
      if (rows.size !== before) save();
      return {
        ...t,
        listByImport: async (id) => structuredClone([...rows.values()].filter((f) => f.importId === id).sort((a, b) => a.position - b.position)),
        async remove(id) {
          rows.delete(id);
          save();
        },
      };
    })(),
    materialImports: (() => {
      const t = table<MaterialImport>(db, 'materialImports', save);
      const files = db.materialImportFiles as Map<string, MaterialImportFile> | undefined;
      return {
        create: t.create, get: t.get, update: t.update,
        listByContractor: async (cid: string) => t.all().filter((x) => x.contractorId === cid),
        // C6 [7]: như ON DELETE CASCADE của Postgres.
        async remove(id: string) {
          (db.materialImports as Map<string, MaterialImport>).delete(id);
          for (const [k, f] of files ?? []) if (f.importId === id) files!.delete(k);
          save();
        },
      };
    })(),
    transferRequests: (() => {
      const t = table<TransferRequest>(db, 'transferRequests', save);
      return {
        ...t,
        findByCode: async (code: string) => t.all().find((r) => r.code === code),
        listByCreator: async (uid: string) => t.all().filter((r) => r.createdBy === uid),
      };
    })(),
    bankTransactions: (() => {
      const t = table<BankTransaction>(db, 'bankTransactions', save);
      return {
        get: t.get,
        update: t.update,
        async insertIfNew(data: Omit<BankTransaction, 'id' | 'createdAt'>) {
          // Như Postgres: trùng (provider, providerTxId) hoặc trùng mã tham chiếu ngân hàng của giao dịch SePay.
          const sameBankRef = (x: BankTransaction) =>
            data.provider === 'sepay' && x.provider === 'sepay' && !!data.referenceCode &&
            x.accountNumber === data.accountNumber && x.referenceCode === data.referenceCode;
          const old = t.all().find((x) => (x.provider === data.provider && x.providerTxId === data.providerTxId) || sameBankRef(x));
          return old ? { tx: old, created: false } : { tx: await t.create(data), created: true };
        },
        listByRequest: async (rid: string) => t.all().filter((x) => x.requestId === rid),
        listByMatch: async (m: BankTransaction['match']) => t.all().filter((x) => x.match === m),
      };
    })(),
    transaction(fn) {
      return fn(this);
    },
  };
}

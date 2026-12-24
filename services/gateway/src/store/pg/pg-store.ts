import { randomUUID } from 'node:crypto';
import { isDeepStrictEqual } from 'node:util';
import { CamelCasePlugin, Kysely, PostgresDialect, sql, type Transaction } from 'kysely';
import pg from 'pg';
import { AppError } from '../../shared/errors.js';
import { migrateProjectRegion } from '../../shared/region.js';
import { MARKET_RECENT_MAX, type StatusGuard, type Store } from '../store.js';
import type { ChangeOrder, ChatAttachment, ChatConversation, ChatMessage, MaterialImportFile, Milestone, Project, Quote, Room } from '../types.js';
import { migrate } from './migrations.js';
import type { Schedule, ScheduleTask } from '../types.js';

// bigint (tiền, số nguyên đồng) → number (an toàn tới 9 triệu tỉ đồng).
pg.types.setTypeParser(20, (v) => Number(v));
// timestamptz → ISO 8601 UTC như bản memory/Firestore.
pg.types.setTypeParser(1184, (v) => new Date(v).toISOString());
// date (ngày báo giá) → 'YYYY-MM-DD' như bản memory (mặc định pg đổi thành Date theo múi giờ máy).
pg.types.setTypeParser(1082, (v) => v);
// numeric (khối lượng, %) giữ chuỗi decimal: không mất chính xác. Cột nào cần number thì đổi ở TableDef.

/** Mô tả 1 bảng: cột JSONB phải stringify khi ghi; cột numeric muốn đọc ra number. */
interface TableDef {
  table: string;
  json?: string[];
  numbers?: string[];
}

type Row = { id: string };
type Db = Kysely<any> | Transaction<any>;

function toDb(def: TableDef, data: Record<string, unknown>) {
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(data)) {
    if (v === undefined) continue;
    if (def.table === 'schedule_tasks' && (k === 'start' || k === 'end')) {
      out[k + 'Date'] = v;
      continue;
    }
    out[k] = def.json?.includes(k) && v !== null ? JSON.stringify(v) : v;
  }
  return out;
}

/** NULL → bỏ khoá (domain dùng field optional), numeric cần number → Number. */
function fromDb<T>(def: TableDef, row: Record<string, unknown> | undefined): T | undefined {
  if (!row) return undefined;
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(row)) {
    if (v === null) continue;
    if (def.table === 'schedule_tasks' && (k === 'startDate' || k === 'endDate')) {
      out[k.slice(0, -4)] = v;
      continue;
    }
    out[k] = def.numbers?.includes(k) ? Number(v) : v;
  }
  return out as T;
}

function table<T extends Row>(db: Db, schema: string, def: TableDef) {
  const q = () => db.withSchema(schema);
  return {
    async create(data: Omit<T, 'id' | 'createdAt'>): Promise<T> {
      const row = await q()
        .insertInto(def.table)
        .values(toDb(def, { ...data, id: randomUUID() }))
        .returningAll()
        .executeTakeFirstOrThrow();
      return fromDb<T>(def, row)!;
    },
    async get(id: string): Promise<T | undefined> {
      if (!isUuid(id)) return undefined;
      return fromDb<T>(def, await q().selectFrom(def.table).selectAll().where('id', '=', id).executeTakeFirst());
    },
    async update(id: string, patch: Partial<T>): Promise<T> {
      const { id: _id, createdAt: _c, ...rest } = patch as Record<string, unknown>;
      const values = toDb(def, rest);
      const row = Object.keys(values).length
        ? await q().updateTable(def.table).set(values).where('id', '=', id).returningAll().executeTakeFirst()
        : await q().selectFrom(def.table).selectAll().where('id', '=', id).executeTakeFirst();
      if (!row) throw new AppError('NOT_FOUND', 'Không tìm thấy');
      return fromDb<T>(def, row)!;
    },
    async where(col: string, val: unknown): Promise<T[]> {
      const rows = await q().selectFrom(def.table).selectAll().where(col, '=', val).orderBy('createdAt').execute();
      return rows.map((r) => fromDb<T>(def, r)!);
    },
    /** Nhập dữ liệu có sẵn id (chuyển từ db.json). */
    async importRow(data: Record<string, unknown>) {
      await q().insertInto(def.table).values(toDb(def, data)).onConflict((oc) => oc.column('id').doNothing()).execute();
    },
  };
}

const isUuid = (s: string) => /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s);

const DEFS = {
  clients: { table: 'clients' },
  chatConversations: { table: 'chat_conversations' },
  chatMessages: { table: 'chat_messages', json: ['system'] },
  chatAttachments: { table: 'chat_attachments' },
  projects: { table: 'projects', json: ['contract', 'progress', 'location', 'handoverOnBehalf'] },
  invites: { table: 'invites' },
  measurements: { table: 'measurements', json: ['aiResult', 'notes', 'openings', 'areas', 'photoIds'] },
  estimates: { table: 'estimates', json: ['items', 'markup', 'result'] },
  quotes: { table: 'quotes', json: ['lines', 'totals', 'warnings', 'terms', 'onBehalf'] },
  milestones: { table: 'milestones', json: ['trigger', 'proofPhotoIds', 'legacyProofPhotos', 'adjustments', 'onBehalf'], numbers: ['percent'] },
  progressUpdates: { table: 'progress_updates', json: ['changes', 'photoIds', 'photoTags', 'legacyPhotos'] },
  schedules: { table: 'schedules' },
  scheduleTasks: { table: 'schedule_tasks' },
  changeOrders: { table: 'change_orders', json: ['lines', 'photoIds', 'legacyPhotos', 'delta', 'warnings', 'deduction', 'onBehalf'] },
  punchItems: { table: 'punch_items' },
  photos: { table: 'photos' },
  previews: { table: 'previews', json: ['surfaces', 'applied', 'notes'] },
  roomConditions: { table: 'room_conditions', json: ['uncheckedLabels'] },
  roomConditionPhotos: { table: 'room_condition_photos', json: ['result'] },
  warrantyClaims: { table: 'warranty_claims' },
  reviews: { table: 'reviews' },
  assistantConversations: { table: 'assistant_conversations', json: ['messages', 'proposal'] },
  contractors: { table: 'contractors', json: ['logo', 'officeLocation', 'specialties'] },
  users: { table: 'users' },
  contractorMaterials: { table: 'contractor_materials', json: ['photo'], numbers: ['unitPriceVnd'] },
  materialPriceHistory: { table: 'material_price_history', numbers: ['unitPriceVnd'] },
  savedShops: { table: 'saved_shops', json: ['openingHours'], numbers: ['rating'] },
  materialImports: { table: 'material_imports', json: ['document', 'messages', 'aiState', 'rows', 'errors', 'result'] },
  materialImportFiles: { table: 'material_import_files', json: ['document'] },
  transferRequests: { table: 'transfer_requests', json: ['bank', 'overpayment'] },
  bankTransactions: { table: 'bank_transactions', json: ['raw', 'proof'] },
} satisfies Record<string, TableDef>;

/** Store trên 1 executor (pool hoặc transaction). */
function storeOn(db: Db, schema: string, root: Kysely<any>): Store {
  const t = <T extends Row>(def: TableDef) => table<T>(db, schema, def);
  const scoped = <T extends Row & { projectId: string; createdAt: string }>(def: TableDef) => {
    const x = t<T>(def);
    return { ...x, listByProject: (pid: string) => (isUuid(pid) ? x.where('projectId', pid) : Promise.resolve([])) };
  };
  const clients = t<any>(DEFS.clients);
  const invites = t<any>(DEFS.invites);
  const projectsT = t<any>(DEFS.projects);
  const q = () => db.withSchema(schema);

  /** F1 [3]: PostgreSQL kiểm tra lại status sau khi chờ giao dịch đang giữ dòng. */
  function guard<T extends Row & { status: string }>(def: TableDef): StatusGuard<T> {
    return {
      async updateIfStatus(id, expected, patch, onConflict = 'reject') {
        const row = await q().updateTable(def.table).set(toDb(def, patch))
          .where('id', '=', id).where('status', '=', expected).returningAll().executeTakeFirst();
        if (row) return fromDb<T>(def, row)!;
        if (onConflict !== 'reload') throw new AppError('INVALID_TRANSITION', 'Trạng thái đã thay đổi, hãy tải lại');
        const latest = await t<T>(def).get(id);
        if (!latest) throw new AppError('NOT_FOUND', 'Không tìm thấy');
        return latest;
      },
    };
  }

  /** Project.rooms nằm ở bảng rooms (theo position), ghép lại khi đọc. */
  async function withRooms(p: Record<string, unknown> | undefined): Promise<Project | undefined> {
    if (!p) return undefined;
    const rooms = await q()
      .selectFrom('rooms')
      .select(['id', 'name', 'kind', 'measurementId'])
      .where('projectId', '=', p.id as string)
      .orderBy('position')
      .execute();
    return { ...p, rooms: rooms.map((r) => fromDb<Room>({ table: 'rooms' }, r)!) } as Project;
  }

  async function saveRooms(projectId: string, rooms: Room[]) {
    const ids = rooms.map((r) => r.id);
    let del = q().deleteFrom('rooms').where('projectId', '=', projectId);
    if (ids.length) del = del.where('id', 'not in', ids);
    await del.execute();
    for (const [position, r] of rooms.entries()) {
      await q()
        .insertInto('rooms')
        .values({ id: r.id, projectId, position, name: r.name, kind: r.kind, measurementId: r.measurementId ?? null })
        .onConflict((oc) =>
          oc.column('id').doUpdateSet({ position, name: r.name, kind: r.kind, measurementId: r.measurementId ?? null }),
        )
        .execute();
    }
  }

  async function listProjects(col: string, val: string) {
    const rows = await q().selectFrom('projects').selectAll().where(col, '=', val).orderBy('createdAt').execute();
    return Promise.all(rows.map((r) => withRooms(fromDb(DEFS.projects, r)) as Promise<Project>));
  }

  return {
    clients: {
      ...clients,
      listByContractor: (cid) => clients.where('contractorId', cid),
      listByLinkedUid: (uid) => clients.where('linkedUid', uid),
      async findByIdentity(cid, phone, email) {
        if (!phone && !email) return undefined;
        const row = await q()
          .selectFrom('clients')
          .selectAll()
          .where('contractorId', '=', cid)
          .where((eb) => eb.or([...(phone ? [eb('phoneE164', '=', phone)] : []), ...(email ? [eb('emailLower', '=', email)] : [])]))
          .executeTakeFirst();
        return fromDb(DEFS.clients, row);
      },
      async remove(id: string) {
        if (isUuid(id)) await q().deleteFrom('clients').where('id', '=', id).execute();
      },
    },
    chatConversations: {
      ...t<ChatConversation>(DEFS.chatConversations),
      async getByClientId(id) {
        if (!isUuid(id)) return undefined;
        return fromDb<ChatConversation>(DEFS.chatConversations, await q().selectFrom('chat_conversations').selectAll().where('clientId', '=', id).executeTakeFirst());
      },
      listByContractor: (id) => t<ChatConversation>(DEFS.chatConversations).where('contractorId', id),
      async listByClientIds(ids) {
        const valid = ids.filter(isUuid);
        if (!valid.length) return [];
        const rows = await q().selectFrom('chat_conversations').selectAll().where('clientId', 'in', valid).execute();
        return rows.map((r) => fromDb<ChatConversation>(DEFS.chatConversations, r)!);
      },
    },
    chatMessages: {
      create: t<ChatMessage>(DEFS.chatMessages).create,
      get: t<ChatMessage>(DEFS.chatMessages).get,
      async findByClientMsgId(cid, uid, id) {
        if (!isUuid(cid)) return undefined;
        const row = await q().selectFrom('chat_messages').selectAll().where('conversationId', '=', cid)
          .where('senderUid', '=', uid).where('clientMsgId', '=', id).executeTakeFirst();
        return fromDb<ChatMessage>(DEFS.chatMessages, row);
      },
      async page(cid, { before, after, limit }) {
        if (!isUuid(cid)) return [];
        let query = q().selectFrom('chat_messages').selectAll().where('conversationId', '=', cid);
        if (before !== undefined) query = query.where('seq', '<', before);
        if (after !== undefined) query = query.where('seq', '>', after);
        const rows = await query.orderBy('seq', after === undefined ? 'desc' : 'asc').limit(limit).execute();
        if (after === undefined) rows.reverse();
        return rows.map((r) => fromDb<ChatMessage>(DEFS.chatMessages, r)!);
      },
      async countUnread(cid, uid, seq) {
        if (!isUuid(cid)) return 0;
        const row = await q().selectFrom('chat_messages').select((eb: any) => eb.fn.countAll().as('count'))
          .where('conversationId', '=', cid).where('senderUid', '!=', uid).where('seq', '>', seq).executeTakeFirstOrThrow() as { count: string | number };
        return Number(row.count);
      },
      async last(cid) {
        if (!isUuid(cid)) return undefined;
        const row = await q().selectFrom('chat_messages').selectAll().where('conversationId', '=', cid).orderBy('seq', 'desc').executeTakeFirst();
        return fromDb<ChatMessage>(DEFS.chatMessages, row);
      },
    },
    chatAttachments: {
      create: t<ChatAttachment>(DEFS.chatAttachments).create,
      get: t<ChatAttachment>(DEFS.chatAttachments).get,
      async listByMessageIds(ids) {
        const valid = ids.filter(isUuid);
        if (!valid.length) return [];
        const rows = await q().selectFrom('chat_attachments').selectAll().where('messageId', 'in', valid).orderBy('createdAt').execute();
        return rows.map((r) => fromDb<ChatAttachment>(DEFS.chatAttachments, r)!);
      },
      async setMessage(ids, messageId) {
        const valid = ids.filter(isUuid);
        if (valid.length) await q().updateTable('chat_attachments').set({ messageId }).where('id', 'in', valid).execute();
      },
    },
    projects: {
      async updateIfStatus(id, expected, patch, onConflict) {
        const row = await guard<Project>(DEFS.projects).updateIfStatus(id, expected, patch, onConflict);
        return (await withRooms({ ...row }))!;
      },
      async create(data) {
        const { rooms, ...rest } = data;
        const p = await projectsT.create(rest);
        await saveRooms(p.id, rooms);
        return (await withRooms(p))!;
      },
      get: async (id) => withRooms(await projectsT.get(id)),
      async update(id, patch) {
        const { rooms, ...rest } = patch;
        const p = await projectsT.update(id, rest);
        if (rooms) await saveRooms(id, rooms);
        return (await withRooms(p))!;
      },
      listByContractor: (cid) => listProjects('contractorId', cid),
      listByClientUid: (uid) => listProjects('clientUid', uid),
    },
    invites: {
      ...invites,
      listByProject: (pid) => (isUuid(pid) ? invites.where('projectId', pid) : Promise.resolve([])),
      async listByIdentity(phone, email) {
        if (!phone && !email) return [];
        const rows = await q()
          .selectFrom('invites')
          .selectAll()
          .where((eb) => eb.or([...(phone ? [eb('phoneE164', '=', phone)] : []), ...(email ? [eb('emailLower', '=', email)] : [])]))
          .orderBy('createdAt')
          .execute();
        return rows.map((r) => fromDb(DEFS.invites, r)!);
      },
    },
    measurements: scoped<any>(DEFS.measurements),
    estimates: scoped<any>(DEFS.estimates),
    quotes: { ...scoped<Quote>(DEFS.quotes), ...guard<Quote>(DEFS.quotes) },
    milestones: { ...scoped<Milestone>(DEFS.milestones), ...guard<Milestone>(DEFS.milestones) },
    progressUpdates: scoped<any>(DEFS.progressUpdates),
    /** F1 [6]: khoá lịch trước khi đọc thanh, ghi các thay đổi trên cùng executor. */
    schedules: {
      async get(projectId, lock = false) {
        if (!isUuid(projectId)) return undefined;
        let query = q().selectFrom('schedules').selectAll().where('projectId', '=', projectId);
        if (lock) query = query.forUpdate();
        const row = await query.executeTakeFirst() as Omit<Schedule, 'tasks'> | undefined;
        if (!row) return undefined;
        const tasks = await q().selectFrom('schedule_tasks').selectAll()
          .where('scheduleId', '=', row.id).orderBy('sort').execute();
        return { ...row, tasks: tasks.map((t) => fromDb<ScheduleTask>(DEFS.scheduleTasks, t)!) };
      },
      async locateTask(id) {
        if (!isUuid(id)) return undefined;
        const row = await q().selectFrom('schedule_tasks')
          .innerJoin('schedules', 'schedules.id', 'schedule_tasks.scheduleId')
          .select(['schedules.projectId', 'schedules.revision']).where('schedule_tasks.id', '=', id).executeTakeFirst();
        return row;
      },
      async save(next, previous) {
        const { tasks, ...header } = next;
        const row = previous
          ? await q().updateTable('schedules').set({ revision: next.revision })
              .where('id', '=', header.id).where('revision', '=', previous.revision).returning('id').executeTakeFirst()
          : await q().insertInto('schedules').values(header).onConflict((oc) => oc.column('projectId').doNothing())
              .returning('id').executeTakeFirst();
        if (!row) throw new AppError('CONFLICT', 'Lịch đã thay đổi, hãy tải lại');
        const before = new Map(previous?.tasks.map((t) => [t.id, t]));
        const added = tasks.filter((t) => !before.has(t.id));
        if (added.length) {
          await q().insertInto('schedule_tasks').values(added.map((t) => toDb(DEFS.scheduleTasks, { ...t }))).execute();
        }
        for (const task of tasks) {
          const old = before.get(task.id);
          before.delete(task.id);
          if (!old || isDeepStrictEqual(task, old)) continue;
          const { start, end, name, workers, doneAt } = task;
          await q().updateTable('schedule_tasks').set({ startDate: start, endDate: end, name, workers, doneAt: doneAt ?? null })
            .where('scheduleId', '=', header.id).where('id', '=', task.id).executeTakeFirstOrThrow();
        }
        if (before.size) await q().deleteFrom('schedule_tasks').where('scheduleId', '=', header.id)
          .where('id', 'in', [...before.keys()]).execute();
      },
    },
    changeOrders: {
      ...scoped<ChangeOrder>(DEFS.changeOrders),
      ...guard<ChangeOrder>(DEFS.changeOrders),
      /** G4 [2]: kiểm tra trạng thái trong cùng lệnh UPDATE, kể cả khi hai yêu cầu đến đồng thời. */
      async updateDraft(id, patch) {
        const values = toDb(DEFS.changeOrders, patch);
        if ('title' in patch && patch.title === undefined) values.title = null;
        const row = await q().updateTable('change_orders').set(values)
          .where('id', '=', id).where('status', '=', 'draft').returningAll().executeTakeFirst();
        if (!row) throw new AppError('INVALID_TRANSITION', 'Phát sinh không còn là nháp');
        return fromDb<ChangeOrder>(DEFS.changeOrders, row)!;
      },
    },
    punchItems: scoped<any>(DEFS.punchItems),
    previews: scoped<any>(DEFS.previews),
    roomConditions: scoped<any>(DEFS.roomConditions),
    roomConditionPhotos: scoped<any>(DEFS.roomConditionPhotos),
    warrantyClaims: scoped<any>(DEFS.warrantyClaims),
    assistantConversations: scoped<any>(DEFS.assistantConversations),
    reviews: {
      ...scoped<any>(DEFS.reviews),
      listByContractor: (cid: string) => t<any>(DEFS.reviews).where('contractorId', cid),
    },
    photos: {
      ...scoped<any>(DEFS.photos),
      async findBySha(pid: string, sha: string) {
        if (!isUuid(pid)) return undefined;
        const row = await q().selectFrom('photos').selectAll().where('projectId', '=', pid).where('sha256', '=', sha).executeTakeFirst();
        return fromDb(DEFS.photos, row);
      },
    },
    users: {
      async get(uid: string) {
        return fromDb(DEFS.users, await q().selectFrom('users').selectAll().where('id', '=', uid).executeTakeFirst());
      },
      async upsert(uid: string, data: Record<string, unknown>) {
        const values = toDb(DEFS.users, { ...data, id: uid, updatedAt: new Date().toISOString() });
        const set = Object.fromEntries(['role', 'phoneE164', 'emailLower', 'displayName'].map((c) => [c, values[c] ?? null]));
        const row = await q()
          .insertInto('users')
          .values(values)
          .onConflict((oc) => oc.column('id').doUpdateSet({ ...set, updatedAt: values.updatedAt }))
          .returningAll()
          .executeTakeFirstOrThrow();
        return fromDb(DEFS.users, row);
      },
    },
    contractorMaterials: {
      ...t<any>(DEFS.contractorMaterials),
      listByContractor: (cid: string) => t<any>(DEFS.contractorMaterials).where('contractorId', cid),
      async get(id: string) {
        if (!isUuid(id)) return undefined;
        return fromDb(DEFS.contractorMaterials, await q().selectFrom('contractor_materials').selectAll().where('id', '=', id).executeTakeFirst());
      },
      async remove(id: string) {
        if (isUuid(id)) await q().deleteFrom('contractor_materials').where('id', '=', id).execute();
      },
    },
    materialPriceHistory: {
      create: t<any>(DEFS.materialPriceHistory).create,
      listByMaterial: (mid: string) => (isUuid(mid) ? t<any>(DEFS.materialPriceHistory).where('materialId', mid) : Promise.resolve([])),
    },
    savedShops: {
      ...t<any>(DEFS.savedShops),
      listByContractor: (cid: string) => t<any>(DEFS.savedShops).where('contractorId', cid),
      async upsert(data: Record<string, unknown>) {
        const now = new Date().toISOString();
        const values = toDb(DEFS.savedShops, { ...data, id: randomUUID() });
        // Lưu lại cùng cửa hàng: cập nhật bản chụp, không đổi id / ngày lưu; note chỉ đổi khi có gửi.
        const snapshot = ['provider', 'cid', 'name', 'address', 'lat', 'lng', 'phone', 'website', 'category', 'rating', 'ratingCount', 'openingHours'];
        const set: Record<string, unknown> = Object.fromEntries(snapshot.map((c) => [c, values[c] ?? null]));
        if (data.note !== undefined) set.note = values.note ?? null;
        const row = await q()
          .insertInto('saved_shops')
          .values(values)
          .onConflict((oc) => oc.columns(['contractorId', 'placeKey']).doUpdateSet({ ...set, updatedAt: now }))
          .returningAll()
          .executeTakeFirstOrThrow();
        return fromDb(DEFS.savedShops, row);
      },
      async remove(id: string) {
        if (isUuid(id)) await q().deleteFrom('saved_shops').where('id', '=', id).execute();
      },
    },
    marketSearches: {
      async record(contractorId: string, query: string, searchedAt: string) {
        await q()
          .insertInto('market_searches')
          .values({ id: randomUUID(), contractorId, query, queryKey: query.toLowerCase(), searchedAt })
          .onConflict((oc) => oc.columns(['contractorId', 'queryKey']).doUpdateSet({ query, searchedAt }))
          .execute();
        const keep = q().selectFrom('market_searches').select('id').where('contractorId', '=', contractorId)
          .orderBy('searchedAt', 'desc').limit(MARKET_RECENT_MAX);
        await q().deleteFrom('market_searches').where('contractorId', '=', contractorId).where('id', 'not in', keep).execute();
      },
      listRecent: (contractorId: string) =>
        q().selectFrom('market_searches').select(['id', 'contractorId', 'query', 'searchedAt'])
          .where('contractorId', '=', contractorId).orderBy('searchedAt', 'desc').execute() as Promise<any[]>,
    },
    /** C6 [1]: nhiều file cùng transaction có cùng created_at, sắp theo position. */
    materialImportFiles: {
      ...t<MaterialImportFile>(DEFS.materialImportFiles),
      async listByImport(id: string) {
        if (!isUuid(id)) return [];
        const rows = await q().selectFrom('material_import_files').selectAll().where('importId', '=', id).orderBy('position').execute();
        return rows.map((r) => fromDb<MaterialImportFile>(DEFS.materialImportFiles, r)!);
      },
      async remove(id: string) {
        if (isUuid(id)) await q().deleteFrom('material_import_files').where('id', '=', id).execute();
      },
    },
    materialImports: {
      ...t<any>(DEFS.materialImports),
      listByContractor: (cid: string) => t<any>(DEFS.materialImports).where('contractorId', cid),
      async remove(id: string) {
        if (isUuid(id)) await q().deleteFrom('material_imports').where('id', '=', id).execute();
      },
    },
    transferRequests: {
      ...t<any>(DEFS.transferRequests),
      async findByCode(code: string) {
        return fromDb(DEFS.transferRequests, await q().selectFrom('transfer_requests').selectAll().where('code', '=', code).executeTakeFirst());
      },
      listByCreator: (uid: string) => t<any>(DEFS.transferRequests).where('createdBy', uid),
    },
    bankTransactions: {
      ...t<any>(DEFS.bankTransactions),
      async insertIfNew(data: Record<string, unknown>) {
        // Idempotency 2 lớp (webhook gửi lại / 2 request song song chỉ ghi 1 lần):
        // UNIQUE (provider, provider_tx_id) và UNIQUE (account_number, reference_code) cho giao dịch SePay (migration 0029).
        // ON CONFLICT không chỉ cột → bỏ qua khi đụng bất kỳ ràng buộc nào, rồi đọc lại bản đã có.
        const row = await q()
          .insertInto('bank_transactions')
          .values(toDb(DEFS.bankTransactions, { ...data, id: randomUUID() }))
          .onConflict((oc) => oc.doNothing())
          .returningAll()
          .executeTakeFirst();
        if (row) return { tx: fromDb(DEFS.bankTransactions, row), created: true };
        const byId = await q()
          .selectFrom('bank_transactions')
          .selectAll()
          .where('provider', '=', data.provider as string)
          .where('providerTxId', '=', data.providerTxId as string)
          .executeTakeFirst();
        const old = byId ?? (await q()
          .selectFrom('bank_transactions')
          .selectAll()
          .where('provider', '=', 'sepay')
          .where('accountNumber', '=', data.accountNumber as string)
          .where('referenceCode', '=', data.referenceCode as string)
          .executeTakeFirstOrThrow());
        return { tx: fromDb(DEFS.bankTransactions, old), created: false };
      },
      listByRequest: (rid: string) => (isUuid(rid) ? t<any>(DEFS.bankTransactions).where('requestId', rid) : Promise.resolve([])),
      listByMatch: (m: string) => t<any>(DEFS.bankTransactions).where('match', m),
    },
    contractors: {
      async get(uid: string) {
        return fromDb(DEFS.contractors, await q().selectFrom('contractors').selectAll().where('id', '=', uid).executeTakeFirst());
      },
      async upsert(uid: string, data: Record<string, unknown>) {
        const values = toDb(DEFS.contractors, { ...data, id: uid, updatedAt: new Date().toISOString() });
        // Trường bị xoá (undefined) phải ghi NULL khi cập nhật.
        const cols = ['displayName', 'phoneE164', 'emailLower', 'companyName', 'address', 'officeLocation', 'taxCode', 'logo', 'priceRegion', 'specialties'];
        const set = Object.fromEntries(cols.map((c) => [c, values[c] ?? null]));
        const row = await q()
          .insertInto('contractors')
          .values(values)
          .onConflict((oc) => oc.column('id').doUpdateSet({ ...set, updatedAt: values.updatedAt }))
          .returningAll()
          .executeTakeFirstOrThrow();
        return fromDb(DEFS.contractors, row);
      },
    },
    async transaction(fn) {
      // Đang trong transaction thì dùng luôn (không lồng).
      if (db !== root) return fn(this);
      return root.transaction().execute((trx) => fn(storeOn(trx, schema, root)));
    },
  } as Store;
}

export interface PgStore extends Store {
  close(): Promise<void>;
  /** Nhập dữ liệu có sẵn id (script chuyển db.json → Postgres). */
  importRows(collection: keyof typeof DEFS, rows: Record<string, unknown>[]): Promise<void>;
  db: Kysely<any>;
}

/** STORAGE_MODE=postgres. Tự chạy migration khi mở. */
export async function createPgStore(url: string, schema = 'app'): Promise<PgStore> {
  const db = new Kysely<any>({
    dialect: new PostgresDialect({ pool: new pg.Pool({ connectionString: url, max: 10 }) }),
    plugins: [new CamelCasePlugin({ maintainNestedObjectKeys: true })],
  });
  await migrate(db, schema);
  const store = storeOn(db, schema, db);
  return Object.assign(store, {
    db,
    close: () => db.destroy(),
    async importRows(collection: keyof typeof DEFS, rows: Record<string, unknown>[]) {
      const def = DEFS[collection] as TableDef;
      for (const r of rows) {
        if (collection === 'projects') {
          const { rooms, ...rest } = r as unknown as Project;
          migrateProjectRegion(rest);
          await table(db, schema, def).importRow(rest as unknown as Record<string, unknown>);
          // Phòng: chèn sau khi có dự án.
          for (const [position, room] of (rooms ?? []).entries()) {
            await db
              .withSchema(schema)
              .insertInto('rooms')
              .values({ id: room.id, projectId: (rest as { id: string }).id, position, name: room.name, kind: room.kind ?? 'other', measurementId: room.measurementId ?? null })
              .onConflict((oc) => oc.column('id').doNothing())
              .execute();
          }
        } else {
          await table(db, schema, def).importRow(r);
        }
      }
    },
  });
}

/** Xoá schema (test). */
export async function dropSchema(db: Kysely<any>, schema: string) {
  await sql.raw(`DROP SCHEMA IF EXISTS ${schema} CASCADE`).execute(db);
}

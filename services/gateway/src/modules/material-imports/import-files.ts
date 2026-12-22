import { randomUUID } from 'node:crypto';
import { extname } from 'node:path';
import type { FastifyBaseLogger } from 'fastify';
import type { Deps } from '../../deps.js';
import { camelize, snakeize } from '../../shared/case.js';
import { AppError } from '../../shared/errors.js';
import { sha256Hex, type StoredFile } from '../../storage/file-storage.js';
import type { Store } from '../../store/store.js';
import type { MaterialImport, MaterialImportFile } from '../../store/types.js';

type Input = { name: string; data: Buffer };
type NewFile = Omit<MaterialImportFile, 'id' | 'createdAt' | 'position'>;
type Document = NonNullable<MaterialImport['document']>;
/** C6 [3]: các file đã đọc nhưng chưa có lượt AI thành công được lưu trong aiState của phiên. */
export type ImportAiState = NonNullable<MaterialImport['aiState']> & {
  new_files?: { file_id: string; file_name: string }[];
};
const formats = new Map([
  ['xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'],
  ['csv', 'text/csv'], ['pdf', 'application/pdf'], ['png', 'image/png'],
  ['jpg', 'image/jpeg'], ['jpeg', 'image/jpeg'], ['heic', 'image/heic'],
]);
const extension = (name: string) => extname(name).slice(1).toLowerCase();
const resource = (ext: string) => ext === 'xlsx' || ext === 'csv' ? 'raw' : 'image';
/** C6 [5b]: ảnh chụp bảng giá do model của assistant đọc (estimator chỉ đọc Excel / CSV / PDF có chữ). */
const isImage = (name: string) => ['png', 'jpg', 'jpeg', 'heic'].includes(extension(name));
const pending = (f: MaterialImportFile) => f.status === 'uploaded' || f.status === 'extracting';

/** C6 [2]: cùng tên bảng cho /source và apply, chỉ thêm định danh nguồn khi gửi assistant. */
function merged(files: MaterialImportFile[], withSource = false): Document | null {
  const ready = files.filter((f) => f.status === 'ready' && f.document);
  const first = ready[0]?.document;
  if (!first || (ready.length === 1 && !withSource)) return first ?? null;
  return {
    kind: ready.length === 1 ? first.kind : 'merged',
    truncated: ready.some((f) => f.document!.truncated),
    sheets: ready.flatMap((f) => f.document!.sheets.map((s, tableIndex) => ({
      ...s, name: ready.length === 1 ? s.name : `[${f.position + 1}] ${s.name}`,
      ...(withSource ? { fileId: f.id, fileName: f.name, tableIndex } : {}),
    }))),
  };
}

/** C6 [1]: DTO dùng chung HTTP và WS, không gửi public_id hay toàn bộ bảng theo từng sự kiện. */
export type ImportFileView = {
  id: string;
  position: number;
  name: string;
  mime: string | null;
  size_bytes: number | null;
  storage_url: string | null;
  thumbnail_url: string | null;
  status: MaterialImportFile['status'];
  error: string | null;
  created_at: string;
};

/** C6 [1]: lưu bản gốc trước, đọc và chạy AI sau. Chỉ tuần tự hoá các thao tác ghi trong cùng phiên. */
export function importFilesService(
  { store, files, python, chatHub }: Deps,
  own: (uid: string, id: string) => Promise<MaterialImport>,
  aiTurn: (m: MaterialImport) => Promise<MaterialImport>,
  log: FastifyBaseLogger,
) {
  const writes = new Map<string, Promise<void>>();
  const turns = new Map<string, MaterialImport>();
  const jobs = new Set<Promise<void>>();

  /** C6 [1]: một gateway như ChatHub. Không giữ khoá trong lúc chờ extract hoặc AI nền. */
  async function serial<T>(id: string, fn: () => Promise<T>): Promise<T> {
    const previous = writes.get(id);
    let unlock!: () => void;
    const lock = new Promise<void>((resolve) => { unlock = resolve; });
    writes.set(id, lock);
    await previous;
    try {
      return await fn();
    } finally {
      if (writes.get(id) === lock) writes.delete(id);
      unlock();
    }
  }

  function background(id: string, run: () => Promise<void>) {
    const job = new Promise<void>((resolve) => setImmediate(resolve)).then(run)
      .catch((err) => log.error({ err, importId: id }, 'Lỗi xử lý phiên nhập vật liệu'))
      .finally(() => jobs.delete(job));
    jobs.add(job);
  }

  async function editable(uid: string, id: string) {
    const m = await own(uid, id);
    if (m.status !== 'open') throw new AppError('CONFLICT', 'Lần nhập này đã xong');
    if (m.mode !== 'ai') throw new AppError('CONFLICT', 'Lần nhập theo mẫu chỉ dùng một file cố định');
    return m;
  }

  async function find(id: string, fileId: string) {
    const f = await store.materialImportFiles.get(fileId);
    if (!f || f.importId !== id) throw new AppError('NOT_FOUND', 'Không tìm thấy file trong lần nhập');
    return f;
  }

  /** C6 [1]: ký lại khi đọc vì URL gốc hết hạn sau một giờ (ADR-0007). */
  function view(f: MaterialImportFile): ImportFileView {
    const ext = extension(f.name);
    const url = f.storagePublicId && files.originalUrl({
      publicId: f.storagePublicId, resourceType: resource(ext), format: ext === 'jpeg' ? 'jpg' : ext,
    }).url;
    return {
      id: f.id, position: f.position, name: f.name, mime: f.mime ?? null, size_bytes: f.sizeBytes ?? null,
      storage_url: url ?? null, thumbnail_url: f.thumbnailUrl ?? null, status: f.status,
      error: f.error ?? null, created_at: f.createdAt,
    };
  }

  function publish(uid: string, f: MaterialImportFile, removed = false) {
    chatHub.publish([uid], {
      type: 'import.file', scope: 'import', importId: f.importId, file: view(f), ...(removed ? { removed } : {}),
    });
  }

  /** C6 [3]: thay nguồn thì dựng lại bảng, giữ các file mới qua nhiều đợt tải chồng nhau tới khi AI trả lời. */
  async function rebuild(s: Store, id: string, list: MaterialImportFile[], change: { hash?: string; extracted?: string } = {}) {
    const previous: ImportAiState | undefined = (await s.materialImports.get(id))?.aiState;
    const fresh = new Set(previous?.new_files?.map((f) => f.file_id));
    if (change.extracted) fresh.add(change.extracted);
    const aiState: ImportAiState = {
      mappings: [], patches: [], excluded: [],
      new_files: list.filter((f) => fresh.has(f.id) && f.status === 'ready')
        .map((f) => ({ file_id: f.id, file_name: f.name })),
    };
    return s.materialImports.update(id, {
      filename: list.map((f) => f.name).join(', '), document: merged(list),
      ...(change.hash !== undefined ? { fileSha256: change.hash } : {}),
      rows: [], errors: [], ready: false, aiState,
      updatedAt: new Date().toISOString(),
    });
  }

  /** C6 [1]: chỉ lượt của tập file hiện tại được lưu kết quả, kể cả khi xoá giữa lượt. */
  function startTurn(m: MaterialImport, list: MaterialImportFile[]) {
    turns.delete(m.id);
    if (!m.document || list.some(pending)) return;
    turns.set(m.id, m);
    background(m.id, async () => {
      try {
        if (turns.get(m.id) === m) await aiTurn(m);
      } finally {
        if (turns.get(m.id) === m) turns.delete(m.id);
      }
    });
  }

  /** C6 [1]: bỏ qua file đã xoá. Lỗi đọc một file không chặn các file còn lại. */
  async function extract(uid: string, f: MaterialImportFile, data: Buffer) {
    const id = f.importId;
    const exists = await serial(id, async () => {
      if (!await store.materialImportFiles.get(f.id)) return false;
      publish(uid, await store.materialImportFiles.update(f.id, { status: 'extracting' }));
      return true;
    });
    if (!exists) return;
    let patch: Partial<MaterialImportFile>;
    try {
      const raw = isImage(f.name)
        ? await python.assistantReadImageTable({ filename: f.name, mime: f.mime ?? 'image/jpeg', image_b64: data.toString('base64') })
        : await python.materialImportExtract({ filename: f.name, file_b64: data.toString('base64') });
      const document = camelize<Document>(raw);
      if (!Array.isArray(document?.sheets)) throw new AppError('UPSTREAM_ERROR', 'Không nhận được bảng của tài liệu');
      patch = { status: 'ready', document };
    } catch (err) {
      const invalid = err instanceof AppError && err.code === 'VALIDATION_ERROR';
      if (!invalid) log.error({ err, fileId: f.id }, 'Lỗi đọc file vật liệu');
      patch = { status: 'failed', error: invalid ? err.message : 'Không đọc được file' };
    }
    await serial(id, async () => {
      if (!await store.materialImportFiles.get(f.id)) return;
      const { updated, list, m } = await store.transaction(async (s) => {
        const updated = await s.materialImportFiles.update(f.id, patch);
        const list = await s.materialImportFiles.listByImport(id);
        return { updated, list, m: await rebuild(s, id, list, { extracted: f.id }) };
      });
      publish(uid, updated);
      startTurn(m, list);
    });
  }

  /** C6 [1]: tải cả đợt trước khi ghi DB, dọn các bản đã tải nếu có lỗi. */
  async function upload(uid: string, id: string, inputs: Input[]) {
    await editable(uid, id);
    if (!inputs.length) throw new AppError('VALIDATION_ERROR', 'Chưa có file');
    const batch = inputs.map(({ name, data }) => {
      const ext = extension(name);
      const mime = formats.get(ext);
      if (!mime || !data.length) throw new AppError('VALIDATION_ERROR', 'File rỗng hoặc sai định dạng');
      return { name, data, ext, mime };
    });
    const stored: StoredFile[] = [];
    const records: NewFile[] = [];
    let added: MaterialImportFile[];
    try {
      for (const { name, data, ext, mime } of batch) {
        const resourceType = resource(ext);
        const file = await files.upload(data, {
          folder: `handoff/material-imports/${id}`, resourceType,
          publicId: resourceType === 'raw' ? `${randomUUID()}.${ext}` : randomUUID(),
        });
        stored.push(file);
        records.push({
          importId: id, name, mime, sizeBytes: data.length, storagePublicId: file.publicId,
          storageUrl: files.originalUrl({ ...file, format: resourceType === 'raw' ? ext : file.format }).url,
          ...(resourceType === 'image' ? { thumbnailUrl: files.thumbnailUrl(file).url } : {}),
          status: 'uploaded',
        });
      }
      added = await serial(id, async () => {
        await editable(uid, id);
        const created = await store.transaction(async (s) => {
          const list = await s.materialImportFiles.listByImport(id);
          let position = (list.at(-1)?.position ?? -1) + 1;
          const result = [];
          for (const row of records) result.push(await s.materialImportFiles.create({ ...row, position: position++ }));
          await rebuild(s, id, [...list, ...result], { hash: !list.length && result.length === 1 ? sha256Hex(inputs[0]!.data) : '' });
          return result;
        });
        turns.delete(id);
        return created;
      });
    } catch (err) {
      for (const file of stored) {
        await files.delete(file.publicId, file.resourceType).catch((cause) => log.error({ err: cause, importId: id }, 'Không dọn được file'));
      }
      throw err;
    }
    for (const f of added) publish(uid, f);
    background(id, async () => {
      for (const [i, f] of added.entries()) await extract(uid, f, inputs[i]!.data);
    });
    return { items: added.map(view) };
  }

  return {
    upload,
    /** C6 [2]: dùng ID file thật cả khi chỉ có một file hoặc phiên cũ vừa chuyển dữ liệu. */
    async assistantDocument(m: MaterialImport) {
      const doc = m.document && (merged(await store.materialImportFiles.listByImport(m.id), true) ?? m.document);
      return snakeize({ filename: m.filename, ...(doc ?? { kind: 'empty', sheets: [] }) });
    },
    async drain() {
      while (jobs.size) await Promise.all(jobs);
    },
    async list(uid: string, id: string) {
      await own(uid, id);
      return { items: (await store.materialImportFiles.listByImport(id)).map(view) };
    },
    async detail(uid: string, id: string, fileId: string) {
      await own(uid, id);
      const f = await find(id, fileId);
      return { ...view(f), document: f.document ?? null };
    },
    async remove(uid: string, id: string, fileId: string) {
      await serial(id, async () => {
        await editable(uid, id);
        const f = await find(id, fileId);
        if (f.storagePublicId) await files.delete(f.storagePublicId, resource(extension(f.name)));
        const { m, list } = await store.transaction(async (s) => {
          await s.materialImportFiles.remove(fileId);
          const list = await s.materialImportFiles.listByImport(id);
          return { list, m: await rebuild(s, id, list, { hash: '' }) };
        });
        publish(uid, f, true);
        startTurn(m, list);
      });
    },
    /** C6 [7]: xoá cả phiên nhập dở: bản gốc trên Cloudinary rồi bản ghi (file theo phiên xoá cùng). */
    async removeSession(uid: string, id: string) {
      await serial(id, async () => {
        const m = await own(uid, id);
        if (m.status !== 'open') throw new AppError('CONFLICT', 'Phiên đã nhập, không xoá được');
        for (const f of await store.materialImportFiles.listByImport(id)) {
          if (f.storagePublicId) {
            await files.delete(f.storagePublicId, resource(extension(f.name))).catch((err) => log.error({ err, importId: id }, 'Không dọn được file'));
          }
        }
        turns.delete(id);
        await store.materialImports.remove(id);
      });
    },
    /** C6 [7]: tên các file của phiên (cho danh sách phiên). */
    async names(id: string) {
      return (await store.materialImportFiles.listByImport(id)).map((f) => f.name);
    },
    saveTurn(m: MaterialImport, patch: Partial<MaterialImport>) {
      return serial(m.id, async () => turns.get(m.id) === m ? store.materialImports.update(m.id, patch) : m);
    },
    whenIdle<T>(uid: string, id: string, fn: () => Promise<T>) {
      return serial(id, async () => {
        await own(uid, id);
        if (turns.has(id) || (await store.materialImportFiles.listByImport(id)).some(pending)) {
          throw new AppError('CONFLICT', 'Đang xử lý file, vui lòng đợi');
        }
        return fn();
      });
    },
  };
}

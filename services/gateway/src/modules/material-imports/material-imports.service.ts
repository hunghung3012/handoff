import { createHash, randomUUID } from 'node:crypto';
import type { FastifyBaseLogger } from 'fastify';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { camelize } from '../../shared/case.js';
import { assistantProgressRelay } from '../../realtime/chat-hub.js';
import { AppError } from '../../shared/errors.js';
import { fold } from '../../shared/text.js';
import { DEFAULT_REGION } from '../../shared/region.js';
import type { AssistantStreamEvent } from '../../clients/python.js';
import type { ImportRow, MaterialImport } from '../../store/types.js';
import { catalogService, recordPrice } from '../catalog/catalog.service.js';
import { importFilesService, type ImportAiState } from './import-files.js';

export const MessageBody = z.object({ text: z.string().trim().min(1).max(2000) });
export const CommitBody = z.object({
  /** Dòng người dùng bỏ chọn trên bảng xem trước (ref). */
  skipRefs: z.array(z.string()).max(1000).default([]),
});

type AssistantReply = NonNullable<MaterialImport['aiState']> & {
  scope?: 'in' | 'out';
  message: string;
  questions: { id: string; text: string; options: string[] }[];
  ready: boolean;
  dropped: string[];
  prompt_version: string;
  model: string;
};

/**
 * Số 13: thợ nhập vật liệu từ file vào "Vật liệu của tôi".
 * - Theo mẫu: estimator đọc + kiểm từng dòng; có lỗi thì báo dòng / cột, không nhập gì.
 * - Qua AI: assistant ghép cột + hỏi người dùng; estimator dựng bảng từ file gốc và kiểm nguồn từng giá (luật 4).
 * Bảng xem trước luôn do server giữ (không nhận dòng từ app) → bấm Nhập là nhập đúng cái đã kiểm (luật 5).
 */
export function materialImportsService(deps: Deps, log: FastifyBaseLogger) {
  const { store, python, chatHub } = deps;
  const catalog = catalogService(deps);
  const files = importFilesService(deps, own, (m) => aiTurn(m, undefined, true), log);

  async function own(uid: string, id: string): Promise<MaterialImport> {
    const m = await store.materialImports.get(id);
    if (!m || m.contractorId !== uid) throw new AppError('NOT_FOUND', 'Không tìm thấy lần nhập');
    return m;
  }

  async function view(m: MaterialImport) {
    const { document: _d, aiState: _s, ...rest } = m;
    const earlier = m.fileSha256 && (await store.materialImports.listByContractor(m.contractorId)).find(
      (x) => x.id !== m.id && x.status === 'committed' && x.fileSha256 === m.fileSha256,
    );
    return {
      ...rest,
      /** C6 [3]: chỉ báo có file gốc để app hiện nút "File gốc", không gửi cả document mỗi lượt. */
      hasSource: Boolean(m.document),
      stats: { total: m.rows.length, ok: m.rows.filter((r) => r.ok).length },
      warnings: earlier ? [`File này đã được nhập lúc ${earlier.committedAt} (${earlier.result?.created ?? 0} vật liệu)`] : [],
    };
  }

  /**
   * C6 [1]: lượt nền lưu kết quả hoặc lỗi trước assistant.done để app đọc lại phiên.
   * C5 [8]: tiến trình đẩy xuống socket của thợ (`assistant.progress` scope `import`, `importId`), thêm bước
   * "Đang kiểm giá" lúc estimator dựng bảng; hết lượt (cả khi lỗi) `assistant.done`. Response + dữ liệu lưu như cũ.
   */
  async function aiTurn(m: MaterialImport, text?: string, background = false): Promise<MaterialImport> {
    const relay = assistantProgressRelay(chatHub, [m.contractorId], { scope: 'import', importId: m.id }, randomUUID());
    try {
      const patch = await aiTurnInner(m, relay.onEvent, text);
      return await (background ? files.saveTurn(m, patch) : store.materialImports.update(m.id, patch));
    } catch (err) {
      if (background) await files.saveTurn(m, { errors: [{ message: 'Không xử lý được lượt AI. Hãy thử lại.' }] });
      throw err;
    } finally {
      relay.done();
    }
  }

  /** C6 [3]: mọi lượt lưu lời nhắn cuối, chỉ dựng bảng khi có dữ liệu và lượt được phép. */
  async function aiTurnInner(m: MaterialImport, onEvent: (e: AssistantStreamEvent) => void, text?: string): Promise<Partial<MaterialImport>> {
    const now = new Date().toISOString();
    const state: ImportAiState = m.aiState ?? { mappings: [], patches: [], excluded: [] };
    let blocked = false;
    const reply = (await python.assistantMaterialImportStream({
      region: DEFAULT_REGION,
      document: await files.assistantDocument(m),
      history: m.messages.map((x) => ({ role: x.role, text: x.text })),
      ...(text ? { text } : { event: 'start' }),
      ...state, new_files: state.new_files ?? [],
      preview: m.rows.map((r) => ({ ref: r.ref, name: r.name, category_id: r.categoryId, unit_price_vnd: r.unitPriceVnd, issues: r.issues, notes: r.notes })),
      preview_total: m.rows.length,
      preview_ok: m.rows.filter((r) => r.ok).length,
    }, (event) => {
      if (event.type === 'blocked') blocked = true;
      onEvent(event);
    })) as AssistantReply;
    // Lớp 1 có thể chặn ngay, khi đó stream chỉ có final.
    const refused = blocked || reply.scope === 'out';
    const turn: Partial<MaterialImport> = {
      promptVersion: reply.prompt_version,
      model: reply.model,
      messages: [
        ...m.messages,
        ...(text ? [{ role: 'user' as const, text, at: now }] : []),
        {
          role: 'assistant', text: reply.message, at: new Date().toISOString(),
          ...(!refused && reply.questions.length ? { questions: reply.questions } : {}),
          ...(!refused && reply.dropped.length ? { dropped: reply.dropped } : {}),
        },
      ],
      updatedAt: new Date().toISOString(),
    };
    if (refused || !m.document?.sheets.some((s) => s.rows.length)) return { ...turn, ready: false };

    onEvent({ type: 'status', key: 'apply', text: 'Đang kiểm giá', state: 'running' });
    const userTexts = [...m.messages.filter((x) => x.role === 'user').map((x) => x.text), ...(text ? [text] : [])];
    const applied = camelize<{ rows: ImportRow[] }>(
      await python.materialImportApply({
        document: m.document,
        mappings: reply.mappings,
        patches: reply.patches,
        excluded: reply.excluded,
        user_texts: userTexts,
      }),
    );
    onEvent({ type: 'status', key: 'apply', text: 'Đang kiểm giá', state: 'done', detail: `${applied.rows.filter((r) => r.ok).length}/${applied.rows.length} dòng` });
    return {
      ...turn,
      errors: [],
      aiState: { mappings: reply.mappings, patches: reply.patches, excluded: reply.excluded },
      rows: applied.rows,
      /** C6 [3]: chặn ready=true khi chưa có dòng nào nhập được. */
      ready: reply.ready && applied.rows.some((r) => r.ok),
    };
  }

  /** C6 [1]: giữ POST multipart cũ và tạo file tương ứng như dữ liệu chuyển từ 0029. */
  async function createLegacy(input: Omit<MaterialImport, 'id' | 'createdAt'>) {
    return store.transaction(async (s) => {
      const m = await s.materialImports.create(input);
      if (m.document) await s.materialImportFiles.create({
        importId: m.id, position: 0, name: m.filename, status: 'ready', document: m.document,
      });
      return m;
    });
  }

  return {
    files,
    template: () => python.materialImportTemplate(),

    /**
     * C6 [7]: các phiên nhập qua AI của thợ, mới nhất trước. `open` = đang dở (mở tiếp / xoá được), `done` = đã nhập.
     * Không tự xoá theo thời gian: phiên dở giữ tới khi thợ xoá.
     */
    async list(uid: string, status?: 'open' | 'done') {
      const all = (await store.materialImports.listByContractor(uid))
        .filter((m) => m.mode === 'ai')
        // Phiên rỗng (chưa file, chưa tin) không tính là phiên dở.
        .filter((m) => m.status !== 'open' || m.messages.length > 0 || Boolean(m.document) || m.rows.length > 0)
        .filter((m) => !status || (status === 'open' ? m.status === 'open' : m.status === 'committed'))
        .sort((a, b) => (b.updatedAt ?? b.createdAt).localeCompare(a.updatedAt ?? a.createdAt));
      return {
        items: await Promise.all(all.map(async (m) => {
          const names = await files.names(m.id);
          const last = m.messages.at(-1);
          return {
            id: m.id, status: m.status, createdAt: m.createdAt, updatedAt: m.updatedAt ?? m.createdAt,
            committedAt: m.committedAt ?? null, fileNames: names.length ? names : (m.filename ? [m.filename] : []),
            stats: { total: m.rows.length, ok: m.rows.filter((r) => r.ok).length }, ready: m.ready,
            lastMessage: last ? { role: last.role, text: last.text.slice(0, 160) } : null,
          };
        })),
      };
    },

    async remove(uid: string, id: string) {
      await files.removeSession(uid, id);
    },

    /** C6 [1]: mở phiên AI ngay, không gọi estimator hay assistant. */
    async createEmpty(uid: string) {
      // C6 [7]: dùng lại phiên rỗng (chưa file, chưa tin) để mỗi lần bấm "Nhập qua AI" không đẻ thêm phiên dở trống.
      for (const m of await store.materialImports.listByContractor(uid)) {
        if (m.mode === 'ai' && m.status === 'open' && !m.messages.length && !(await files.names(m.id)).length) return { id: m.id };
      }
      const { id } = await store.materialImports.create({
        contractorId: uid, mode: 'ai', filename: '', fileSha256: '', status: 'open',
        messages: [], ready: false, rows: [], errors: [],
      });
      return { id };
    },

    async create(uid: string, mode: 'template' | 'ai', filename: string, data: Buffer) {
      if (!data.length) throw new AppError('VALIDATION_ERROR', 'File rỗng');
      const body = { filename, file_b64: data.toString('base64') };
      const base = {
        contractorId: uid, mode, filename, fileSha256: createHash('sha256').update(data).digest('hex'),
        status: 'open' as const, messages: [], ready: false, rows: [], errors: [],
      };
      if (mode === 'template') {
        const r = camelize<{ sheet?: string; rows: (Omit<ImportRow, 'ref' | 'aiFilled' | 'issues' | 'notes' | 'ok'> & { row: number })[]; errors: MaterialImport['errors'] }>(
          await python.materialImportParse(body),
        );
        const rows: ImportRow[] = r.rows.map(({ row, ...x }) => ({
          ...x, ref: `${r.sheet ?? 'Vật liệu'}!R${row}`, priceSource: 'document', aiFilled: [], issues: [], notes: [], ok: true,
        }));
        /** C6 [3]: lưu bảng thô cho mode template để xem File gốc; lỗi extract (422) thì bỏ qua. */
        let document: MaterialImport['document'];
        try {
          document = camelize<MaterialImport['document']>(await python.materialImportExtract(body));
        } catch (e) {
          if (!(e instanceof AppError && e.code === 'VALIDATION_ERROR')) throw e;
        }
        return view(await createLegacy({ ...base, ...(document ? { document } : {}), rows, errors: r.errors, ready: rows.length > 0 && r.errors.length === 0 }));
      }
      const document = camelize<MaterialImport['document']>(await python.materialImportExtract(body));
      const m = await createLegacy({ ...base, document });
      return view(await aiTurn(m));
    },

    async get(uid: string, id: string) {
      return view(await own(uid, id));
    },

    /** C6 [1]: bảng gộp của những file đã đọc, cùng cấu trúc với /source cũ. */
    async source(uid: string, id: string) {
      const m = await own(uid, id);
      if (!m.document) throw new AppError('NOT_FOUND', 'Lần nhập này không lưu file gốc');
      return {
        kind: m.document.kind,
        truncated: Boolean(m.document.truncated),
        sheets: m.document.sheets ?? [],
      };
    },

    async message(uid: string, id: string, text: string) {
      const m = await own(uid, id);
      if (m.mode !== 'ai') throw new AppError('CONFLICT', 'Lần nhập theo mẫu không có trò chuyện với AI');
      if (m.status !== 'open') throw new AppError('CONFLICT', 'Lần nhập này đã xong');
      return view(await aiTurn(m, text));
    },

    /** Nhập các dòng đạt (trừ dòng bỏ chọn) vào "Vật liệu của tôi": trùng tên + nhóm + hãng + quy cách → cập nhật. */
    async commit(uid: string, id: string, { skipRefs }: z.infer<typeof CommitBody>) {
      const m = await own(uid, id);
      if (m.status !== 'open') throw new AppError('CONFLICT', 'Lần nhập này đã xong');
      if (m.mode === 'template' && m.errors.length) throw new AppError('CONFLICT', 'File còn lỗi định dạng, sửa file rồi tải lại');
      const skip = new Set(skipRefs);
      const rows = m.rows.filter((r) => r.ok && !skip.has(r.ref));
      if (!rows.length) throw new AppError('CONFLICT', 'Không có dòng nào nhập được');
      const cats = (await catalog.categories()).items;
      const batchId = randomUUID();
      const now = new Date().toISOString();
      const key = (x: { name?: string; categoryId?: string; brand?: string; spec?: string }) =>
        [fold(x.name), x.categoryId, fold(x.brand), fold(x.spec)].join('|');
      const result = await store.transaction(async (s) => {
        const mine = new Map((await s.contractorMaterials.listByContractor(uid)).map((x) => [key(x), x]));
        let created = 0;
        let updated = 0;
        for (const r of rows) {
          const c = cats.find((x) => x.id === r.categoryId);
          if (!c || !r.name || !r.unitPriceVnd) continue; // estimator đã kiểm; phòng dữ liệu cũ
          const data = {
            categoryId: c.id, name: r.name, unit: c.unit, unitPriceVnd: r.unitPriceVnd,
            ...(r.brand ? { brand: r.brand } : {}), ...(r.spec ? { spec: r.spec } : {}), ...(r.note ? { note: r.note } : {}),
            ...(r.code ? { code: r.code } : {}), ...(r.color ? { color: r.color } : {}), ...(r.origin ? { origin: r.origin } : {}),
            ...(r.supplier ? { supplier: r.supplier } : {}), ...(r.quotedAt ? { quotedAt: r.quotedAt } : {}),
            priceSource: r.priceSource ?? 'document', ...(r.priceRef ? { priceRef: r.priceRef } : {}),
            source: m.mode, importBatchId: batchId,
          };
          const old = mine.get(key(r));
          if (old) {
            const x = await s.contractorMaterials.update(old.id, { ...data, updatedAt: now });
            // C6 [1]: lịch sử giá chỉ ghi khi giá đổi.
            if (x.unitPriceVnd !== old.unitPriceVnd) await recordPrice(s, x, m.mode);
            updated++;
          } else {
            const x = await s.contractorMaterials.create({ ...data, contractorId: uid });
            await recordPrice(s, x, m.mode);
            mine.set(key(x), x);
            created++;
          }
        }
        await s.materialImports.update(m.id, { status: 'committed', batchId, committedAt: now, result: { created, updated }, updatedAt: now });
        return { created, updated };
      });
      return { ...result, batchId, skipped: m.rows.length - rows.length };
    },
  };
}

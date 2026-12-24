import type { Config } from '../config.js';
import { AppError } from '../shared/errors.js';

/**
 * C5 [4]: 1 sự kiện tiến trình của trợ lý (NDJSON từ `/chat/stream`, xem docs/03-services/assistant.md):
 * C6 [2b]: `blocked` báo app bỏ phần tạm của lượt. `final` / `error` thành kết quả / AppError.
 */
export type AssistantStreamEvent = { type: 'status' | 'thinking' | 'text' | 'pending' | 'blocked'; [k: string]: unknown };

/** F1 [6]: công là chuỗi decimal, chỉ estimator cộng và đổi ra số ngày. */
export interface PlanInput {
  start_date: string;
  workers: number;
  work_sunday: boolean;
  lines: { index: number; norm_code: string; labor: Record<string, unknown>[]; days?: number; workers?: number }[];
  free_tasks: { id: string; name: string; kind: 'work' | 'wait'; days: number }[];
  order?: string[];
}
export interface TaskDates { ref: string; start: string; end: string }
export interface PlanOutput {
  tasks: (TaskDates & { work_days: number; labor_cong: string | null; basis: 'norm' | 'default' | 'manual' })[];
  end_date: string;
}
export interface ShiftInput {
  tasks: (TaskDates & { kind: 'work' | 'wait'; done: boolean; percent: number })[];
  changed_ref: string;
  new_end: string;
  work_sunday: boolean;
}

/** Gọi service Python nội bộ (ADR-0001). Thêm service mới: thêm 1 hàm ở đây. */
export interface PythonServices {
  schedulePlan(body: PlanInput): Promise<PlanOutput>;
  scheduleShift(body: ShiftInput): Promise<{ tasks: TaskDates[] }>;
  estimatorHealth(): Promise<unknown>;
  visionHealth(): Promise<unknown>;
  quoteCalc(body: unknown): Promise<unknown>;
  /** estimator: diện tích sàn/trần/tường từ số đo (snake_case như API Python). */
  geometryAreas(body: unknown): Promise<unknown>;
  /** vision: đo phòng từ 2 ảnh. Chậm (MoGe CPU ~1–3 phút) → gọi trong job nền. */
  measure(body: unknown): Promise<unknown>;
  /** vision C3: thư viện mẫu bề mặt (không có giá). */
  textures(): Promise<unknown>;
  /** vision C3: ảnh 1 mẫu bề mặt. Không có → NOT_FOUND. */
  textureImage(id: string): Promise<{ data: Buffer; contentType: string }>;
  /** vision C3: dán mẫu lên 1 ảnh phòng → ảnh trước/sau (base64 JPEG). Chậm như measure → job nền. */
  retexture(body: unknown): Promise<unknown>;
  /** vision B6: gợi ý tình trạng tường từ 1 ảnh (ViT, CPU vài giây; lần đầu nạp model ~10–20 s). */
  wallCondition(body: { photo: string; grid: number }): Promise<unknown>;
  /** assistant C5: 1 lượt chat (LLM, có thể vài chục giây). Lỗi LLM → UPSTREAM_ERROR có lý do. */
  assistantChat(body: unknown): Promise<unknown>;
  /** C5 [4]: như assistantChat nhưng nhận dần sự kiện tiến trình (onEvent); trả response cuối (giống assistantChat). */
  assistantChatStream(body: unknown, onEvent: (e: AssistantStreamEvent) => void): Promise<unknown>;
  /** assistant C5: ảnh minh hoạ (tạm: ảnh giữ chỗ). */
  assistantImage(body: unknown): Promise<unknown>;
  /** C5 [4]: đọc phòng và chuẩn hoá yêu cầu chỉnh trước bước xác nhận. */
  assistantInspect(body: unknown): Promise<unknown>;
  assistantEditRequest(body: unknown): Promise<unknown>;
  /** estimator J1: bảng giá đã nạp. */
  adminPriceTables(): Promise<unknown>;
  /** estimator J1: nạp PDF công bố giá (apply=false: xem trước). Chậm (đọc PDF nhiều trang) → timeout dài. */
  adminPriceImport(body: unknown): Promise<unknown>;
  /** estimator A2: khu vực có bảng giá. */
  catalogRegions(): Promise<unknown>;
  /** estimator: công việc theo bề mặt + giá vật liệu chính. */
  catalogWorks(region: string): Promise<unknown>;
  /** C2 [2.3]: danh sách và chi tiết định mức TT38. */
  catalogWorkItems(query: string): Promise<unknown>;
  catalogWorkItem(region: string, code: string): Promise<unknown>;
  /** estimator C1: nhóm vật liệu + bộ lọc. */
  materialCategories(region: string): Promise<unknown>;
  /** estimator C1: tìm vật liệu; `query` là query string đã mã hoá (snake_case). */
  materials(query: string): Promise<unknown>;
  /** estimator C1: chi tiết 1 vật liệu. Không có → NOT_FOUND. */
  material(id: string, region: string): Promise<unknown>;
  /** estimator C8: đọc đơn vị, quy cách từ tên món + khoảng giá tham khảo. */
  marketAnalyze(body: { items: { id: string; title: string; price_vnd: number; seller: string }[] }): Promise<unknown>;
  /** estimator C4: so phương án theo dòng + tổng (chênh so với phương án đầu). */
  estimatesCompare(body: unknown): Promise<unknown>;
  /** estimator: chênh lệch tiền phát sinh (thêm − bớt). */
  quoteDelta(body: unknown): Promise<unknown>;
  /** estimator: PDF báo giá / hợp đồng / biên bản (E6, H2) / biên nhận chuyển khoản (G4). */
  renderDocument(kind: 'quote' | 'contract' | 'acceptance' | 'receipt', body: unknown): Promise<Buffer>;
  /** estimator: chia giá trị HĐ theo % đợt. */
  paymentsSchedule(body: { total_vnd: number; percents: string[] }): Promise<{ amounts_vnd: number[] }>;
  /** estimator F3: trừ phát sinh giảm vào các đợt chưa trả (thứ tự gateway đưa), mỗi đợt ≥ 0. */
  paymentsDeduct(body: { amounts_vnd: number[]; deduct_vnd: number }): Promise<{
    amounts_vnd: number[];
    deducted_vnd: number[];
    remaining_vnd: number;
  }>;
  /** estimator G4: đối soát chuyển khoản (tổng đã nhận so với số yêu cầu). */
  paymentsReconcile(body: { requested_vnd: number; received_vnd: number[] }): Promise<{
    received_vnd: number;
    remaining_vnd: number;
    over_vnd: number;
    status: 'unpaid' | 'partial' | 'paid' | 'overpaid';
  }>;
  /** estimator số 13: file Excel mẫu nhập vật liệu. */
  materialImportTemplate(): Promise<{ data: Buffer; contentType: string }>;
  /** estimator số 13: đọc file theo mẫu → dòng đã chuẩn hoá hoặc lỗi dòng / cột. 422 = file sai loại / hỏng. */
  materialImportParse(body: { filename: string; file_b64: string }): Promise<unknown>;
  /** estimator số 13: đọc nguyên bảng thô (cho AI). */
  materialImportExtract(body: { filename: string; file_b64: string }): Promise<unknown>;
  /** C6 [5b]: assistant đọc ảnh chụp bảng giá giấy → bảng nháp (cùng dạng extract, thêm `uncertain`). */
  assistantReadImageTable(body: { filename: string; mime: string; image_b64: string }): Promise<unknown>;
  /** estimator số 13: dựng bảng từ cách ghép cột của AI + kiểm nguồn giá. */
  materialImportApply(body: unknown): Promise<unknown>;
  /** assistant số 13: 1 lượt chat nhập vật liệu qua AI (LLM, có thể vài chục giây). */
  assistantMaterialImport(body: unknown): Promise<unknown>;
  /** C5 [8]: như assistantMaterialImport nhưng nhận dần sự kiện tiến trình. */
  assistantMaterialImportStream(body: unknown, onEvent: (e: AssistantStreamEvent) => void): Promise<unknown>;
  /** estimator: % hoàn thành chung theo trọng số giá trị. */
  progressOverall(body: { lines: { weight_vnd: number; percent: string }[] }): Promise<{ overall_pct: string }>;
  /** estimator: giá trị HĐ + phát sinh. */
  contractValue(body: { base_vnd: number; change_orders_vnd: number[] }): Promise<{ change_orders_vnd: number; total_vnd: number }>;
}

export function createPythonServices(config: Config, fetchImpl: typeof fetch = fetch): PythonServices {
  async function call(base: string, path: string, init?: RequestInit, timeoutMs = 30_000) {
    let res: Response;
    try {
      res = await fetchImpl(`${base}${path}`, {
        ...init,
        headers: {
          'content-type': 'application/json',
          ...(config.INTERNAL_KEY ? { 'x-internal-key': config.INTERNAL_KEY } : {}),
          ...init?.headers,
        },
        signal: AbortSignal.timeout(timeoutMs),
      });
    } catch (e) {
      throw new AppError('UPSTREAM_ERROR', `Không gọi được ${base}${path}: ${(e as Error).message}`);
    }
    const body = await res.json().catch(() => ({}));
    if (!res.ok) throw upstreamError(res.status, (body as { detail?: unknown }).detail, path, body);
    return body;
  }
  /** Lỗi service Python → AppError (dùng chung cho JSON và luồng NDJSON). */
  function upstreamError(status: number, detail: unknown, path: string, body?: unknown) {
    if (status === 422) {
      return new AppError('VALIDATION_ERROR', typeof detail === 'string' ? detail : 'Service từ chối dữ liệu', body ?? { detail });
    }
    // Service Python trả {detail: "..."} (tiếng Việt): đưa nguyên thông điệp cho app, kèm mã HTTP để tra log.
    const msg = typeof detail === 'string' ? detail : `${path} trả ${status}`;
    return new AppError('UPSTREAM_ERROR', msg, { status, path });
  }
  /**
   * C5 [4]: POST rồi đọc NDJSON (1 dòng JSON / sự kiện) tới `final` → trả `response`; `error` → AppError như call().
   * Hết luồng mà không có `final` → UPSTREAM_ERROR.
   */
  async function callStream(base: string, path: string, body: unknown, onEvent: (e: AssistantStreamEvent) => void,
    timeoutMs: number): Promise<unknown> {
    let res: Response;
    try {
      res = await fetchImpl(`${base}${path}`, {
        method: 'POST',
        body: JSON.stringify(body),
        headers: {
          'content-type': 'application/json',
          ...(config.INTERNAL_KEY ? { 'x-internal-key': config.INTERNAL_KEY } : {}),
        },
        signal: AbortSignal.timeout(timeoutMs),
      });
    } catch (e) {
      throw new AppError('UPSTREAM_ERROR', `Không gọi được ${base}${path}: ${(e as Error).message}`);
    }
    if (!res.ok || !res.body) {
      const b = await res.json().catch(() => ({}));
      throw upstreamError(res.status, (b as { detail?: unknown }).detail, path, b);
    }
    const reader = res.body.pipeThrough(new TextDecoderStream()).getReader();
    let buf = '';
    const handle = (line: string): { done: true; value: unknown } | undefined => {
      if (!line.trim()) return undefined;
      let ev: { type?: string; response?: unknown; message?: unknown; status?: number };
      try {
        ev = JSON.parse(line);
      } catch {
        throw new AppError('UPSTREAM_ERROR', `${path} trả dòng không phải JSON`, { path });
      }
      if (ev.type === 'final') return { done: true, value: ev.response };
      if (ev.type === 'error') throw upstreamError(ev.status ?? 503, ev.message, path);
      onEvent(ev as AssistantStreamEvent);
      return undefined;
    };
    try {
      for (;;) {
        const { value, done } = await reader.read();
        if (value) buf += value;
        const lines = buf.split('\n');
        buf = done ? '' : (lines.pop() ?? '');
        for (const line of lines) {
          const r = handle(line);
          if (r) return r.value;
        }
        if (done) break;
      }
    } catch (e) {
      if (e instanceof AppError) throw e;
      throw new AppError('UPSTREAM_ERROR', `${path} đứt giữa chừng: ${(e as Error).message}`, { path });
    } finally {
      reader.cancel().catch(() => {});
    }
    throw new AppError('UPSTREAM_ERROR', `${path} kết thúc mà không có kết quả`, { path });
  }
  async function callPdf(base: string, path: string, body: unknown): Promise<Buffer> {
    let res: Response;
    try {
      res = await fetchImpl(`${base}${path}`, {
        method: 'POST',
        body: JSON.stringify(body),
        headers: {
          'content-type': 'application/json',
          ...(config.INTERNAL_KEY ? { 'x-internal-key': config.INTERNAL_KEY } : {}),
        },
        signal: AbortSignal.timeout(60_000),
      });
    } catch (e) {
      throw new AppError('UPSTREAM_ERROR', `Không gọi được ${base}${path}: ${(e as Error).message}`);
    }
    if (!res.ok) throw new AppError('UPSTREAM_ERROR', `${path} trả ${res.status}`, await res.text().catch(() => ''));
    return Buffer.from(await res.arrayBuffer());
  }
  async function callBinary(base: string, path: string): Promise<{ data: Buffer; contentType: string }> {
    let res: Response;
    try {
      res = await fetchImpl(`${base}${path}`, {
        headers: config.INTERNAL_KEY ? { 'x-internal-key': config.INTERNAL_KEY } : {},
        signal: AbortSignal.timeout(30_000),
      });
    } catch (e) {
      throw new AppError('UPSTREAM_ERROR', `Không gọi được ${base}${path}: ${(e as Error).message}`);
    }
    if (res.status === 404) throw new AppError('NOT_FOUND', `Không tìm thấy ${path}`);
    if (!res.ok) throw new AppError('UPSTREAM_ERROR', `${path} trả ${res.status}`);
    return { data: Buffer.from(await res.arrayBuffer()), contentType: res.headers.get('content-type') ?? 'application/octet-stream' };
  }
  return {
    renderDocument: (kind, body) => callPdf(config.ESTIMATOR_URL, `/documents/${kind}`, body),
    estimatorHealth: () => call(config.ESTIMATOR_URL, '/health'),
    visionHealth: () => call(config.VISION_URL, '/health'),
    quoteCalc: (body) => call(config.ESTIMATOR_URL, '/quote/calc', { method: 'POST', body: JSON.stringify(body) }),
    geometryAreas: (body) =>
      call(config.ESTIMATOR_URL, '/geometry/areas', { method: 'POST', body: JSON.stringify(body) }),
    schedulePlan: (body) =>
      call(config.ESTIMATOR_URL, '/schedule/plan', { method: 'POST', body: JSON.stringify(body) }) as Promise<PlanOutput>,
    scheduleShift: (body) =>
      call(config.ESTIMATOR_URL, '/schedule/shift', { method: 'POST', body: JSON.stringify(body) }) as Promise<{ tasks: TaskDates[] }>,
    paymentsSchedule: (body) =>
      call(config.ESTIMATOR_URL, '/payments/schedule', { method: 'POST', body: JSON.stringify(body) }) as Promise<{ amounts_vnd: number[] }>,
    paymentsDeduct: (body) =>
      call(config.ESTIMATOR_URL, '/payments/deduct', { method: 'POST', body: JSON.stringify(body) }) as Promise<{
        amounts_vnd: number[];
        deducted_vnd: number[];
        remaining_vnd: number;
      }>,
    paymentsReconcile: (body) =>
      call(config.ESTIMATOR_URL, '/payments/reconcile', { method: 'POST', body: JSON.stringify(body) }) as ReturnType<
        PythonServices['paymentsReconcile']
      >,
    materialImportTemplate: () => callBinary(config.ESTIMATOR_URL, '/materials/import/template'),
    materialImportParse: (body) =>
      call(config.ESTIMATOR_URL, '/materials/import/parse', { method: 'POST', body: JSON.stringify(body) }, 60_000),
    materialImportExtract: (body) =>
      call(config.ESTIMATOR_URL, '/materials/import/extract', { method: 'POST', body: JSON.stringify(body) }, 60_000),
    assistantReadImageTable: (body) =>
      call(config.ASSISTANT_URL, '/material-import/read-image', { method: 'POST', body: JSON.stringify(body) }, 3 * 60_000),
    materialImportApply: (body) =>
      call(config.ESTIMATOR_URL, '/materials/import/apply', { method: 'POST', body: JSON.stringify(body) }),
    assistantMaterialImport: (body) =>
      call(config.ASSISTANT_URL, '/material-import/chat', { method: 'POST', body: JSON.stringify(body) }, 5 * 60_000),
    assistantMaterialImportStream: (body, onEvent) =>
      callStream(config.ASSISTANT_URL, '/material-import/chat/stream', body, onEvent, 5 * 60_000),
    progressOverall: (body) =>
      call(config.ESTIMATOR_URL, '/progress/overall', { method: 'POST', body: JSON.stringify(body) }) as Promise<{ overall_pct: string }>,
    contractValue: (body) =>
      call(config.ESTIMATOR_URL, '/contract/value', { method: 'POST', body: JSON.stringify(body) }) as Promise<{ change_orders_vnd: number; total_vnd: number }>,
    estimatesCompare: (body) =>
      call(config.ESTIMATOR_URL, '/estimates/compare', { method: 'POST', body: JSON.stringify(body) }),
    quoteDelta: (body) => call(config.ESTIMATOR_URL, '/quote/delta', { method: 'POST', body: JSON.stringify(body) }),
    assistantChat: (body) =>
      call(config.ASSISTANT_URL, '/chat', { method: 'POST', body: JSON.stringify(body) }, 5 * 60_000),
    assistantChatStream: (body, onEvent) => callStream(config.ASSISTANT_URL, '/chat/stream', body, onEvent, 5 * 60_000),
    assistantImage: (body) =>
      call(config.ASSISTANT_URL, '/images/generate', { method: 'POST', body: JSON.stringify(body) }, 4 * 60_000),
    assistantInspect: (body) =>
      call(config.ASSISTANT_URL, '/images/inspect', { method: 'POST', body: JSON.stringify(body) }, 5 * 60_000),
    assistantEditRequest: (body) =>
      call(config.ASSISTANT_URL, '/images/edit-request', { method: 'POST', body: JSON.stringify(body) }, 5 * 60_000),
    adminPriceTables: () => call(config.ESTIMATOR_URL, '/admin/price-tables'),
    adminPriceImport: (body) =>
      call(config.ESTIMATOR_URL, '/admin/price-imports', { method: 'POST', body: JSON.stringify(body) }, 10 * 60_000),
    catalogRegions: () => call(config.ESTIMATOR_URL, '/catalog/regions'),
    catalogWorks: (region) => call(config.ESTIMATOR_URL, `/catalog/works?region=${encodeURIComponent(region)}`),
    catalogWorkItems: (query) => call(config.ESTIMATOR_URL, `/catalog/work-items?${query}`),
    catalogWorkItem: async (region, code) => {
      try {
        return await call(config.ESTIMATOR_URL, `/catalog/work-items/${encodeURIComponent(code)}?region=${encodeURIComponent(region)}`);
      } catch (e) {
        if (e instanceof AppError && (e.details as { status?: number })?.status === 404) {
          throw new AppError('NOT_FOUND', e.message);
        }
        throw e;
      }
    },
    materialCategories: (region) =>
      call(config.ESTIMATOR_URL, `/catalog/material-categories?region=${encodeURIComponent(region)}`),
    marketAnalyze: (body) => call(config.ESTIMATOR_URL, '/market/analyze', { method: 'POST', body: JSON.stringify(body) }),
    materials: (query) => call(config.ESTIMATOR_URL, `/catalog/materials?${query}`),
    material: async (id, region) => {
      try {
        return await call(config.ESTIMATOR_URL, `/catalog/materials/${encodeURIComponent(id)}?region=${encodeURIComponent(region)}`);
      } catch (e) {
        if (e instanceof AppError && (e.details as { status?: number } | undefined)?.status === 404) {
          throw new AppError('NOT_FOUND', e.message);
        }
        throw e;
      }
    },
    textures: () => call(config.VISION_URL, '/textures'),
    textureImage: (id) => callBinary(config.VISION_URL, `/textures/${encodeURIComponent(id)}/image`),
    retexture: (body) =>
      call(config.VISION_URL, '/retexture', { method: 'POST', body: JSON.stringify(body) }, 15 * 60_000),
    wallCondition: (body) =>
      call(config.VISION_URL, '/wall-condition', { method: 'POST', body: JSON.stringify(body) }, 3 * 60_000),
    measure: (body) =>
      call(config.VISION_URL, '/measure', { method: 'POST', body: JSON.stringify(body) }, 15 * 60_000),
  };
}

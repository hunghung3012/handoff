import type { Config } from '../config.js';
import { AppError } from '../shared/errors.js';

/** Gọi service Python nội bộ (ADR-0001). Thêm service mới: thêm 1 hàm ở đây. */
export interface PythonServices {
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
  /** assistant C5: ảnh minh hoạ (tạm: ảnh giữ chỗ). */
  assistantImage(body: unknown): Promise<unknown>;
  /** estimator J1: bảng giá đã nạp. */
  adminPriceTables(): Promise<unknown>;
  /** estimator J1: nạp PDF công bố giá (apply=false: xem trước). Chậm (đọc PDF nhiều trang) → timeout dài. */
  adminPriceImport(body: unknown): Promise<unknown>;
  /** estimator A2: khu vực có bảng giá. */
  catalogRegions(): Promise<unknown>;
  /** estimator: công việc theo bề mặt + giá vật liệu chính. */
  catalogWorks(region: string): Promise<unknown>;
  /** estimator C1: nhóm vật liệu + bộ lọc. */
  materialCategories(region: string): Promise<unknown>;
  /** estimator C1: tìm vật liệu; `query` là query string đã mã hoá (snake_case). */
  materials(query: string): Promise<unknown>;
  /** estimator C1: chi tiết 1 vật liệu. Không có → NOT_FOUND. */
  material(id: string, region: string): Promise<unknown>;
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
  /** estimator số 13: dựng bảng từ cách ghép cột của AI + kiểm nguồn giá. */
  materialImportApply(body: unknown): Promise<unknown>;
  /** assistant số 13: 1 lượt chat nhập vật liệu qua AI (LLM, có thể vài chục giây). */
  assistantMaterialImport(body: unknown): Promise<unknown>;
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
    if (res.status === 422) {
      const detail = (body as { detail?: unknown }).detail;
      throw new AppError('VALIDATION_ERROR', typeof detail === 'string' ? detail : 'Service từ chối dữ liệu', body);
    }
    if (!res.ok) {
      // Service Python trả {detail: "..."} (tiếng Việt): đưa nguyên thông điệp cho app, kèm mã HTTP để tra log.
      const detail = (body as { detail?: unknown }).detail;
      const msg = typeof detail === 'string' ? detail : `${path} trả ${res.status}`;
      throw new AppError('UPSTREAM_ERROR', msg, { status: res.status, path });
    }
    return body;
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
    materialImportApply: (body) =>
      call(config.ESTIMATOR_URL, '/materials/import/apply', { method: 'POST', body: JSON.stringify(body) }),
    assistantMaterialImport: (body) =>
      call(config.ASSISTANT_URL, '/material-import/chat', { method: 'POST', body: JSON.stringify(body) }, 5 * 60_000),
    progressOverall: (body) =>
      call(config.ESTIMATOR_URL, '/progress/overall', { method: 'POST', body: JSON.stringify(body) }) as Promise<{ overall_pct: string }>,
    contractValue: (body) =>
      call(config.ESTIMATOR_URL, '/contract/value', { method: 'POST', body: JSON.stringify(body) }) as Promise<{ change_orders_vnd: number; total_vnd: number }>,
    estimatesCompare: (body) =>
      call(config.ESTIMATOR_URL, '/estimates/compare', { method: 'POST', body: JSON.stringify(body) }),
    quoteDelta: (body) => call(config.ESTIMATOR_URL, '/quote/delta', { method: 'POST', body: JSON.stringify(body) }),
    assistantChat: (body) =>
      call(config.ASSISTANT_URL, '/chat', { method: 'POST', body: JSON.stringify(body) }, 5 * 60_000),
    assistantImage: (body) =>
      call(config.ASSISTANT_URL, '/images/generate', { method: 'POST', body: JSON.stringify(body) }, 2 * 60_000),
    adminPriceTables: () => call(config.ESTIMATOR_URL, '/admin/price-tables'),
    adminPriceImport: (body) =>
      call(config.ESTIMATOR_URL, '/admin/price-imports', { method: 'POST', body: JSON.stringify(body) }, 10 * 60_000),
    catalogRegions: () => call(config.ESTIMATOR_URL, '/catalog/regions'),
    catalogWorks: (region) => call(config.ESTIMATOR_URL, `/catalog/works?region=${encodeURIComponent(region)}`),
    materialCategories: (region) =>
      call(config.ESTIMATOR_URL, `/catalog/material-categories?region=${encodeURIComponent(region)}`),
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

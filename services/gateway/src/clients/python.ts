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
  /** estimator: công việc theo bề mặt + giá vật liệu chính. */
  catalogWorks(region: string): Promise<unknown>;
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
    if (!res.ok) throw new AppError('UPSTREAM_ERROR', `${path} trả ${res.status}`, body);
    return body;
  }
  return {
    estimatorHealth: () => call(config.ESTIMATOR_URL, '/health'),
    visionHealth: () => call(config.VISION_URL, '/health'),
    quoteCalc: (body) => call(config.ESTIMATOR_URL, '/quote/calc', { method: 'POST', body: JSON.stringify(body) }),
    geometryAreas: (body) =>
      call(config.ESTIMATOR_URL, '/geometry/areas', { method: 'POST', body: JSON.stringify(body) }),
    catalogWorks: (region) => call(config.ESTIMATOR_URL, `/catalog/works?region=${encodeURIComponent(region)}`),
    measure: (body) =>
      call(config.VISION_URL, '/measure', { method: 'POST', body: JSON.stringify(body) }, 15 * 60_000),
  };
}

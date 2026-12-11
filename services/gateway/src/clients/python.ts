import type { Config } from '../config.js';
import { AppError } from '../shared/errors.js';

/** Gọi service Python nội bộ (ADR-0001). Thêm service mới: thêm 1 hàm ở đây. */
export interface PythonServices {
  estimatorHealth(): Promise<unknown>;
  visionHealth(): Promise<unknown>;
  quoteCalc(body: unknown): Promise<unknown>;
}

export function createPythonServices(config: Config, fetchImpl: typeof fetch = fetch): PythonServices {
  async function call(base: string, path: string, init?: RequestInit) {
    let res: Response;
    try {
      res = await fetchImpl(`${base}${path}`, {
        ...init,
        headers: {
          'content-type': 'application/json',
          ...(config.INTERNAL_KEY ? { 'x-internal-key': config.INTERNAL_KEY } : {}),
          ...init?.headers,
        },
        signal: AbortSignal.timeout(30_000),
      });
    } catch (e) {
      throw new AppError('UPSTREAM_ERROR', `Không gọi được ${base}${path}: ${(e as Error).message}`);
    }
    const body = await res.json().catch(() => ({}));
    if (res.status === 422) throw new AppError('VALIDATION_ERROR', 'Service từ chối dữ liệu', body);
    if (!res.ok) throw new AppError('UPSTREAM_ERROR', `${path} trả ${res.status}`, body);
    return body;
  }
  return {
    estimatorHealth: () => call(config.ESTIMATOR_URL, '/health'),
    visionHealth: () => call(config.VISION_URL, '/health'),
    quoteCalc: (body) => call(config.ESTIMATOR_URL, '/quote/calc', { method: 'POST', body: JSON.stringify(body) }),
  };
}

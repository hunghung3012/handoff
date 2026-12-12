import { AppError } from '../shared/errors.js';

export type FetchFn = typeof fetch;

/** GET JSON từ nhà cung cấp bản đồ; lỗi mạng / HTTP → UPSTREAM_ERROR có thông điệp dễ hiểu (không lộ token). */
export async function getJson(fetchImpl: FetchFn, url: URL, headers: Record<string, string> = {}): Promise<any> {
  let res: Response;
  try {
    res = await fetchImpl(url, { headers, signal: AbortSignal.timeout(10_000) });
  } catch (e) {
    const code = (e as Error & { cause?: { code?: string } }).cause?.code ?? '';
    const why = code === 'ENOTFOUND'
      ? `không phân giải được tên miền ${url.host} (DNS mạng đang chặn?)`
      : (e as Error).name === 'TimeoutError' ? 'quá 10 giây không trả lời' : (e as Error).message;
    throw new AppError('UPSTREAM_ERROR', `Không gọi được dịch vụ bản đồ: ${why}`);
  }
  if (res.status === 401 || res.status === 403) {
    throw new AppError('UPSTREAM_ERROR', `Dịch vụ bản đồ từ chối token (${res.status}): kiểm tra MAPBOX_TOKEN / giới hạn URL của token`);
  }
  if (res.status === 429) throw new AppError('RATE_LIMITED', 'Dịch vụ bản đồ đang giới hạn tần suất, thử lại sau ít giây');
  if (!res.ok) throw new AppError('UPSTREAM_ERROR', `Dịch vụ bản đồ trả ${res.status}`);
  return res.json();
}

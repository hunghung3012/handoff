import { describe, expect, it } from 'vitest';
import { createPythonServices } from '../src/clients/python.js';
import { loadConfig } from '../src/config.js';
import { AppError } from '../src/shared/errors.js';

const respond = (status: number, body: unknown) =>
  (async () => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } })) as typeof fetch;

describe('gọi service Python: thông điệp lỗi đến được app', () => {
  it('422 (ảnh không đo được) → VALIDATION_ERROR với lý do tiếng Việt', async () => {
    const py = createPythonServices(loadConfig({}), respond(422, { detail: 'Không thấy đủ mặt sàn trong ảnh' }));
    await expect(py.measure({})).rejects.toMatchObject({ code: 'VALIDATION_ERROR', message: 'Không thấy đủ mặt sàn trong ảnh' });
  });

  it('503/500 có detail → UPSTREAM_ERROR giữ thông điệp (hồi quy "/measure trả 500")', async () => {
    const py = createPythonServices(loadConfig({}), respond(503, { detail: 'Dịch vụ đo chưa sẵn sàng (chưa nạp được model). Thử lại sau.' }));
    const e = (await py.measure({}).catch((x) => x)) as AppError;
    expect(e.code).toBe('UPSTREAM_ERROR');
    expect(e.message).toContain('chưa sẵn sàng');
    expect(e.details).toEqual({ status: 503, path: '/measure' });
  });

  it('5xx không có detail → thông điệp chung có mã', async () => {
    const py = createPythonServices(loadConfig({}), respond(500, {}));
    await expect(py.measure({})).rejects.toMatchObject({ message: '/measure trả 500' });
  });
});

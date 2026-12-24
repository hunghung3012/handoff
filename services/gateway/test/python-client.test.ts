import { describe, expect, it } from 'vitest';
import { createPythonServices } from '../src/clients/python.js';
import { loadConfig } from '../src/config.js';
import { AppError } from '../src/shared/errors.js';

const respond = (status: number, body: unknown) =>
  (async () => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } })) as typeof fetch;

describe('gọi service Python: thông điệp lỗi đến được app', () => {
  it('C5 [4]: gửi JSON nội bộ đến đúng các endpoint ảnh assistant', async () => {
    const paths: string[] = [];
    const config = loadConfig({ INTERNAL_KEY: 'test-only' });
    const py = createPythonServices(config, async (url, init) => {
      expect(init?.method).toBe('POST');
      expect(new Headers(init?.headers).get('x-internal-key')).toBe('test-only');
      expect(JSON.parse(String(init?.body))).toEqual({ test: true });
      paths.push(String(url));
      return Response.json({});
    });
    await py.assistantInspect({ test: true });
    await py.assistantEditRequest({ test: true });
    await py.assistantImage({ test: true });
    expect(paths).toEqual(['inspect', 'edit-request', 'generate'].map((p) => config.ASSISTANT_URL + '/images/' + p));
  });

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

  it('C3 ảnh mẫu: trả bytes + content-type, có X-Internal-Key; 404 → NOT_FOUND', async () => {
    let seen: Headers | undefined;
    const ok = (async (_u: string, init?: RequestInit) => {
      seen = new Headers(init?.headers);
      return new Response(new Uint8Array([0x89, 0x50]), { status: 200, headers: { 'content-type': 'image/png' } });
    }) as typeof fetch;
    const py = createPythonServices(loadConfig({ INTERNAL_KEY: 'k' }), ok);
    const img = await py.textureImage('G01');
    expect(img).toEqual({ data: Buffer.from([0x89, 0x50]), contentType: 'image/png' });
    expect(seen?.get('x-internal-key')).toBe('k');
    const missing = createPythonServices(loadConfig({}), respond(404, { detail: 'x' }));
    await expect(missing.textureImage('XX')).rejects.toMatchObject({ code: 'NOT_FOUND' });
  });
});

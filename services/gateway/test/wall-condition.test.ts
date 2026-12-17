import { describe, expect, it } from 'vitest';
import { fakeJpeg, KHACH, multipart, testApp, THO } from './helpers.js';

const visionResult = {
  mode: 'vit',
  model: 'vit_b_16@a439a2422325',
  width: 800,
  height: 600,
  grid: 2,
  overall: [{ label: 'Minor_Crack', label_vi: 'Nứt nhỏ', p: 0.8 }],
  overall_uncertain: false,
  tiles: [{ row: 0, col: 1, box: [0.5, 0, 1, 0.5], label: 'Minor_Crack', label_vi: 'Nứt nhỏ', confidence: 0.9, uncertain: false }],
  findings: [{ label: 'Minor_Crack', label_vi: 'Nứt nhỏ', max_confidence: 0.9, whole_image: true, tiles: [[0, 1]] }],
  notes: ['thợ xác nhận'],
};

function upload(fields: Record<string, string>, file?: Buffer) {
  return multipart(fields, file ? [file] : []);
}

describe('B6: đánh giá tình trạng tường (thử nghiệm)', () => {
  it('gửi ảnh dạng data URL sang vision, trả camelCase', async () => {
    let sent: { photo: string; grid: number } | undefined;
    const app = await testApp({ python: { wallCondition: async (b) => ((sent = b), visionResult) } });
    const m = upload({ grid: '2' }, fakeJpeg('tuong'));
    const r = await app.inject({ method: 'POST', url: '/v1/wall-condition/assess', headers: { ...THO, ...m.headers }, payload: m.payload });
    expect(r.statusCode).toBe(200);
    expect(sent!.grid).toBe(2);
    expect(sent!.photo.startsWith('data:image/jpeg;base64,')).toBe(true);
    expect(Buffer.from(sent!.photo.split(',')[1]!, 'base64')).toEqual(fakeJpeg('tuong'));
    const b = r.json();
    expect(b.overall[0]).toEqual({ label: 'Minor_Crack', labelVi: 'Nứt nhỏ', p: 0.8 });
    expect(b.findings[0]).toMatchObject({ maxConfidence: 0.9, wholeImage: true, tiles: [[0, 1]] });
    expect(b.tiles[0].labelVi).toBe('Nứt nhỏ');
  });

  it('mặc định chia 3 × 3; từ chối grid sai, file không phải ảnh, thiếu ảnh', async () => {
    let grid = 0;
    const app = await testApp({ python: { wallCondition: async (b) => ((grid = b.grid), visionResult) } });
    const post = (m: ReturnType<typeof upload>) =>
      app.inject({ method: 'POST', url: '/v1/wall-condition/assess', headers: { ...THO, ...m.headers }, payload: m.payload });
    expect((await post(upload({}, fakeJpeg('a')))).statusCode).toBe(200);
    expect(grid).toBe(3);
    expect((await post(upload({ grid: '5' }, fakeJpeg('a')))).statusCode).toBe(400);
    expect((await post(upload({}, Buffer.from('khong phai anh')))).json().error.message).toContain('JPG, PNG hoặc HEIC');
    expect((await post(upload({ grid: '2' }))).statusCode).toBe(400);
  });

  it('chỉ thợ được dùng; trang thử chỉ bật ở dev', async () => {
    const app = await testApp({ python: { wallCondition: async () => visionResult } });
    const m = upload({}, fakeJpeg('a'));
    const r = await app.inject({ method: 'POST', url: '/v1/wall-condition/assess', headers: { ...KHACH, ...m.headers }, payload: m.payload });
    expect(r.statusCode).toBe(403);
    const page = await app.inject({ url: '/dev/wall-condition' });
    expect(page.statusCode).toBe(200);
    expect(page.body).toContain('/v1/wall-condition/assess');

    const prod = await testApp({ env: { AUTH_MODE: 'firebase', ALLOW_DEV_LOGIN: 'false' } });
    expect((await prod.inject({ url: '/dev/wall-condition' })).statusCode).toBe(404);
  });

  it('lỗi vision (thiếu model) chuyển thành UPSTREAM_ERROR có lý do', async () => {
    const { AppError } = await import('../src/shared/errors.js');
    const app = await testApp({
      python: {
        wallCondition: async () => {
          throw new AppError('UPSTREAM_ERROR', 'Model đánh giá tường chưa sẵn sàng: Không thấy trọng số');
        },
      },
    });
    const m = upload({}, fakeJpeg('a'));
    const r = await app.inject({ method: 'POST', url: '/v1/wall-condition/assess', headers: { ...THO, ...m.headers }, payload: m.payload });
    expect(r.statusCode).toBe(502);
    expect(r.json().error.message).toContain('chưa sẵn sàng');
  });
});

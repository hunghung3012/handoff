import { describe, expect, it } from 'vitest';
import { THO, testApp } from './helpers.js';

type App = Awaited<ReturnType<typeof testApp>>;

/** multipart tay (không thêm thư viện): mode + 1 file. fakePython đọc nội dung file như JSON mô tả kết quả. */
function upload(app: App, mode: string, content: object, headers: Record<string, string> = THO, filename = 'bao-gia.xlsx') {
  const b = '----handofftest';
  const body = Buffer.concat([
    Buffer.from(`--${b}\r\nContent-Disposition: form-data; name="mode"\r\n\r\n${mode}\r\n`),
    Buffer.from(`--${b}\r\nContent-Disposition: form-data; name="file"; filename="${filename}"\r\nContent-Type: application/octet-stream\r\n\r\n`),
    Buffer.from(JSON.stringify(content)),
    Buffer.from(`\r\n--${b}--\r\n`),
  ]);
  return app.inject({ method: 'POST', url: '/v1/me/materials/imports', headers: { ...headers, 'content-type': `multipart/form-data; boundary=${b}` }, payload: body });
}

const ROW = { row: 2, name: 'Gạch vân gỗ 60x60', category_id: 'gach-lat-nen', unit: 'm2', unit_price_vnd: 185000, brand: 'Viglacera', code: 'VG6601', quoted_at: '2026-12-15' };

describe('Số 12–13: vật liệu của tôi + nhập từ file', () => {
  it('thuộc tính mới + nhãn nguồn giá; sửa giá tay → nguồn "thợ nhập"', async () => {
    const app = await testApp();
    const r = await app.inject({ method: 'POST', url: '/v1/me/materials', headers: THO, payload: {
      categoryId: 'gach-lat-nen', name: 'Gạch A', unitPriceVnd: 100000, code: 'A1', color: 'Xám', origin: 'Việt Nam', supplier: 'Đại lý B', quotedAt: '2026-12-01',
    } });
    expect(r.statusCode).toBe(201);
    expect(r.json()).toMatchObject({ code: 'A1', color: 'Xám', quotedAt: '2026-12-01', priceSource: 'manual', importedVia: 'manual', source: { label: 'Giá thợ nhập' } });
    expect((await app.inject({ method: 'POST', url: '/v1/me/materials', headers: THO, payload: { categoryId: 'gach-lat-nen', name: 'x', unitPriceVnd: 1, quotedAt: '15/12/2026' } })).statusCode).toBe(400);
  });

  it('theo mẫu: hợp lệ → xem trước → nhập; trùng tên+nhóm+hãng → cập nhật giá; file đã nhập → cảnh báo', async () => {
    const app = await testApp();
    const s = await upload(app, 'template', { rows: [ROW, { ...ROW, row: 3, name: 'Gạch B', brand: null, code: null }] });
    expect(s.statusCode).toBe(201);
    const v = s.json();
    expect(v).toMatchObject({ mode: 'template', status: 'open', ready: true, stats: { total: 2, ok: 2 }, errors: [] });
    expect(v.rows[0]).toMatchObject({ ref: 'Vật liệu!R2', name: 'Gạch vân gỗ 60x60', categoryId: 'gach-lat-nen', unitPriceVnd: 185000, priceSource: 'document' });

    const c = await app.inject({ method: 'POST', url: `/v1/me/materials/imports/${v.id}/commit`, headers: THO, payload: { skipRefs: ['Vật liệu!R3'] } });
    expect(c.json()).toMatchObject({ created: 1, updated: 0, skipped: 1 });
    const mine = (await app.inject({ url: '/v1/me/materials', headers: THO })).json().items;
    expect(mine).toHaveLength(1);
    expect(mine[0]).toMatchObject({ name: 'Gạch vân gỗ 60x60', code: 'VG6601', importedVia: 'template', priceSource: 'document', importBatchId: c.json().batchId, source: { label: 'Giá từ file báo giá' } });
    expect((await app.inject({ method: 'POST', url: `/v1/me/materials/imports/${v.id}/commit`, headers: THO, payload: {} })).statusCode).toBe(409);

    // Nạp lại cùng vật liệu giá mới (file khác) → cập nhật, không tạo trùng.
    const s2 = (await upload(app, 'template', { rows: [{ ...ROW, unit_price_vnd: 190000 }], v: 2 })).json();
    expect((await app.inject({ method: 'POST', url: `/v1/me/materials/imports/${s2.id}/commit`, headers: THO, payload: {} })).json()).toMatchObject({ created: 0, updated: 1 });
    expect((await app.inject({ url: '/v1/me/materials', headers: THO })).json().items[0].unitPriceVnd).toBe(190000);
    // Cùng file đã nhập lần trước → cảnh báo (không chặn).
    const again = (await upload(app, 'template', { rows: [ROW, { ...ROW, row: 3, name: 'Gạch B', brand: null, code: null }] })).json();
    expect(again.warnings[0]).toContain('đã được nhập');
  });

  it('theo mẫu: lỗi định dạng → báo dòng / cột, không nhập được; file sai loại → 400', async () => {
    const app = await testApp();
    const v = (await upload(app, 'template', { errors: [{ sheet: 'Vật liệu', row: 4, column: 'Đơn giá (đồng)', message: "'1tr2' không phải số tiền" }] })).json();
    expect(v).toMatchObject({ ready: false, errors: [{ row: 4, column: 'Đơn giá (đồng)' }] });
    expect((await app.inject({ method: 'POST', url: `/v1/me/materials/imports/${v.id}/commit`, headers: THO, payload: {} })).statusCode).toBe(409);
    expect((await upload(app, 'template', { bad: 'Chỉ nhận Excel (.xlsx), CSV hoặc PDF' })).statusCode).toBe(400);
    expect((await upload(app, 'khac', {})).statusCode).toBe(400);
  });

  it('qua AI: lượt đầu ghép cột, người dùng nói giá → AI điền (có nguồn), dòng đủ → nhập; người khác không xem được', async () => {
    const turns: unknown[] = [];
    const doc = { sheets: [{ name: 'BG', rows: [['Tên hàng', 'Đơn giá'], ['Gạch vân gỗ', '185.000'], ['Gạch chống trơn', '']] }] };
    const mapping = { sheet: 'BG', first_row: 2, columns: { name: 0, unit_price: 1 }, category_id: 'gach-lat-nen' };
    const replies = [
      { message: 'File có 2 vật liệu gạch, dòng 2 chưa có giá.', questions: [{ id: 'p', text: 'Giá gạch chống trơn?', options: ['Tôi nhập giá', 'Lấy giá Sở XD'] }], mappings: [mapping], patches: [], excluded: [], ready: false },
      { message: 'Đã điền giá 150.000 đ.', questions: [], mappings: [mapping], patches: [{ ref: 'BG!R3', field: 'unit_price_vnd', value: '150000', price_source: 'user' }], excluded: [], ready: true },
    ];
    const app = await testApp({ python: {
      assistantMaterialImport: async (body) => {
        turns.push(body);
        return { ...replies[turns.length - 1]!, dropped: [], prompt_version: 'material-import/1.0.0', model: 'fake:fake-1', tool_calls: 0 };
      },
    } });
    const s = (await upload(app, 'ai', doc)).json();
    expect(s).toMatchObject({ mode: 'ai', ready: false, stats: { total: 2, ok: 1 }, promptVersion: 'material-import/1.0.0' });
    expect(s.messages[0]).toMatchObject({ role: 'assistant', questions: [{ id: 'p' }] });
    expect(s.rows[1]).toMatchObject({ ref: 'BG!R3', ok: false, issues: ['Thiếu đơn giá'] });
    expect(s.document).toBeUndefined();
    expect(turns[0]).toMatchObject({ event: 'start', document: { filename: 'bao-gia.xlsx' } });

    expect((await app.inject({ url: `/v1/me/materials/imports/${s.id}`, headers: { 'x-dev-user': 'tho2:contractor' } })).statusCode).toBe(404);

    const t2 = (await app.inject({ method: 'POST', url: `/v1/me/materials/imports/${s.id}/messages`, headers: THO, payload: { text: 'gạch chống trơn giá 150.000' } })).json();
    expect(t2).toMatchObject({ ready: true, stats: { total: 2, ok: 2 } });
    expect(t2.rows[1]).toMatchObject({ unitPriceVnd: 150000, priceSource: 'user' });
    expect(t2.messages.map((m: { role: string }) => m.role)).toEqual(['assistant', 'user', 'assistant']);
    // Lượt 2 gửi AI: lịch sử + trạng thái cũ + bảng đã dựng (dòng còn lỗi).
    expect(turns[1]).toMatchObject({ text: 'gạch chống trơn giá 150.000', mappings: [mapping], preview_ok: 1, history: [{ role: 'assistant' }] });

    const c = (await app.inject({ method: 'POST', url: `/v1/me/materials/imports/${s.id}/commit`, headers: THO, payload: {} })).json();
    expect(c).toMatchObject({ created: 2, updated: 0 });
    const mine = (await app.inject({ url: '/v1/me/materials', headers: THO })).json().items;
    expect(mine.find((m: { name: string }) => m.name === 'Gạch chống trơn')).toMatchObject({ priceSource: 'user', importedVia: 'ai', source: { label: 'Giá thợ báo khi nhập qua AI' } });
    expect((await app.inject({ method: 'POST', url: `/v1/me/materials/imports/${s.id}/messages`, headers: THO, payload: { text: 'nữa' } })).statusCode).toBe(409);
  });

  it('tải file mẫu', async () => {
    const app = await testApp();
    const r = await app.inject({ url: '/v1/me/materials/import-template.xlsx', headers: THO });
    expect(r.statusCode).toBe(200);
    expect(r.headers['content-disposition']).toContain('mau-nhap-vat-lieu.xlsx');
  });

  it('C6 [3]: xem file gốc (/source) cho cả AI và theo mẫu, người khác 404, và chặn ready khi 0 dòng ok', async () => {
    const doc = { sheets: [{ name: 'BG', rows: [['Tên hàng', 'Đơn giá'], ['Keo', '12500']] }] };
    const app = await testApp({
      python: {
        assistantMaterialImport: async () => ({
          message: 'Đã xong nhưng chưa ghép được.',
          questions: [],
          mappings: [],
          patches: [],
          excluded: [],
          ready: true,
          dropped: ['Chưa ghép được cột nào nên chưa thể nhập'],
          prompt_version: 'material-import/1.3.0',
          model: 'fake:fake-1',
          tool_calls: 0,
        }),
      },
    });
    const aiRes = await upload(app, 'ai', doc);
    expect(aiRes.statusCode).toBe(201);
    const aiSession = aiRes.json();
    expect(aiSession.hasSource).toBe(true);
    expect(aiSession.ready).toBe(false);

    const srcAi = await app.inject({ url: `/v1/me/materials/imports/${aiSession.id}/source`, headers: THO });
    expect(srcAi.statusCode).toBe(200);
    expect(srcAi.json()).toEqual({ kind: 'xlsx', truncated: false, sheets: doc.sheets });
    expect((await app.inject({ url: `/v1/me/materials/imports/${aiSession.id}/source`, headers: { 'x-dev-user': 'tho2:contractor' } })).statusCode).toBe(404);

    const tplRes = await upload(app, 'template', {
      rows: [ROW],
      sheets: [{ name: 'Vật liệu', rows: [['Tên vật liệu*', 'Nhóm*', 'Đơn giá (đồng)*'], ['Gạch vân gỗ 60x60', 'Gạch lát nền', '185000']] }],
    });
    expect(tplRes.statusCode).toBe(201);
    expect(tplRes.json().hasSource).toBe(true);
    const srcTpl = await app.inject({ url: `/v1/me/materials/imports/${tplRes.json().id}/source`, headers: THO });
    expect(srcTpl.statusCode).toBe(200);
    expect(srcTpl.json().sheets[0].rows[1][0]).toBe('Gạch vân gỗ 60x60');
  });
});

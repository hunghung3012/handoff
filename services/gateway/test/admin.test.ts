import { randomUUID } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { KHACH, THO, testApp } from './helpers.js';

const ADMIN = { 'x-dev-user': 'ad1:admin' };
const pdf = (tag: string) => Buffer.concat([Buffer.from('%PDF-1.4 '), Buffer.from(tag)]);

function form(fields: Record<string, string>, files: { name: string; data: Buffer }[]) {
  const b = `----handoff${randomUUID()}`;
  const parts: Buffer[] = [];
  for (const [k, v] of Object.entries(fields)) parts.push(Buffer.from(`--${b}\r\nContent-Disposition: form-data; name="${k}"\r\n\r\n${v}\r\n`));
  for (const f of files) {
    parts.push(Buffer.from(`--${b}\r\nContent-Disposition: form-data; name="file"; filename="${f.name}"\r\nContent-Type: application/pdf\r\n\r\n`), f.data, Buffer.from('\r\n'));
  }
  parts.push(Buffer.from(`--${b}--\r\n`));
  return { payload: Buffer.concat(parts), headers: { 'content-type': `multipart/form-data; boundary=${b}` } };
}

const FIELDS = { region: 'ha-noi', period: '2026Q4', asOf: '2026-12-31', issuer: 'Sở Xây dựng Hà Nội', docNo: '04/2026/CBGVL-SXD' };

describe('J1: quản trị nạp công bố giá', () => {
  it('chỉ admin (vai admin hoặc ADMIN_UIDS); thợ / khách → 403', async () => {
    const app = await testApp({ env: { ADMIN_UIDS: 'tho-admin, x' } });
    expect((await app.inject({ url: '/v1/admin/me', headers: ADMIN })).json()).toEqual({ admin: true });
    expect((await app.inject({ url: '/v1/admin/me', headers: { 'x-dev-user': 'tho-admin:contractor' } })).json()).toEqual({ admin: true });
    expect((await app.inject({ url: '/v1/admin/me', headers: THO })).json()).toEqual({ admin: false });
    expect((await app.inject({ url: '/v1/admin/price-tables', headers: KHACH })).statusCode).toBe(403);
    const t = await app.inject({ url: '/v1/admin/price-tables', headers: ADMIN });
    expect(t.json().items[0]).toMatchObject({ id: 'ha-noi-2026q3', asOf: '2026-10-15', published: 9 });
  });

  it('xem trước (apply=false) rồi nạp: gửi đủ PDF + tên; thiếu file / sai kỳ → 400', async () => {
    const app = await testApp();
    const f = form({ ...FIELDS, titles: JSON.stringify(['Phụ lục 1']) }, [{ name: 'pl1.pdf', data: pdf('a') }, { name: 'Phu luc 2.pdf', data: pdf('bb') }]);
    const prev = await app.inject({ method: 'POST', url: '/v1/admin/price-imports', headers: { ...ADMIN, ...f.headers }, payload: f.payload });
    expect(prev.statusCode).toBe(200);
    expect(prev.json()).toMatchObject({
      tableId: 'ha-noi-2026q4', applied: false,
      documents: [{ title: 'Phụ lục 1', bytes: 10 }, { title: 'Phu luc 2', bytes: 11 }],
      prices: [{ resourceId: 'tile_floor', median: 220000 }], unmatchedRules: ['paint'],
    });
    const go = form({ ...FIELDS, apply: 'true' }, [{ name: 'pl1.pdf', data: pdf('a') }]);
    expect((await app.inject({ method: 'POST', url: '/v1/admin/price-imports', headers: { ...ADMIN, ...go.headers }, payload: go.payload })).json().applied).toBe(true);

    const none = form(FIELDS, []);
    expect((await app.inject({ method: 'POST', url: '/v1/admin/price-imports', headers: { ...ADMIN, ...none.headers }, payload: none.payload })).statusCode).toBe(400);
    const bad = form({ ...FIELDS, period: 'Q4/2026' }, [{ name: 'a.pdf', data: pdf('a') }]);
    expect((await app.inject({ method: 'POST', url: '/v1/admin/price-imports', headers: { ...ADMIN, ...bad.headers }, payload: bad.payload })).statusCode).toBe(400);
    const byTho = form(FIELDS, [{ name: 'a.pdf', data: pdf('a') }]);
    expect((await app.inject({ method: 'POST', url: '/v1/admin/price-imports', headers: { ...THO, ...byTho.headers }, payload: byTho.payload })).statusCode).toBe(403);
  });
});

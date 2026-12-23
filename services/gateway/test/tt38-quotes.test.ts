import { expect, it } from 'vitest';
import { KHACH, THO, fakePython, post, setupEstimate, testApp } from './helpers.js';

it('C2 [2.3]: thợ xác nhận giá ước tính, khách không thấy nguồn nội bộ qua API hay PDF', async () => {
  const app = await testApp({ python: {
    quoteCalc: async (input) => {
      const result = await fakePython.quoteCalc(input) as { lines: { resources: unknown[] }[] };
      result.lines[0]!.resources.push({ id: 'ngoi', price_basis: 'estimated', price_note: 'Ghi chú riêng',
        borrowed_from: 'Đà Nẵng' });
      return { ...result, warnings: ['Ước tính (1 vật tư): Ngói', 'Mượn giá (1 vật tư): Gạch'],
        estimated_resources: [{ id: 'ngoi', name: 'Ngói', unit: 'viên', unit_price: 123, lines: ['Lợp mái'] }] };
    },
    quoteDelta: async (input) => {
      expect(input).toMatchObject({ add_items: [{ surface: 'other', work: 'BA.18202', quantity: '2' }] });
      return { delta: { min: 1, median: 2, max: 3 }, warnings: ['Mượn giá (1 vật tư): Aptomat'] };
    },
  } });
  const { project, estimate } = await setupEstimate(app);
  const base = '/v1/projects/' + project.id;
  const e = (await app.inject({ url: '/v1/estimates/' + estimate.id, headers: THO })).json();
  expect(e.result.lines[0].resources[0]).toMatchObject({ priceBasis: 'estimated', priceNote: 'Ghi chú riêng' });
  const draft = (await post(app, base + '/quotes', THO, { estimateId: estimate.id })).json();
  const url = '/v1/quotes/' + draft.id;
  for (const payload of [{}, { acknowledgeEstimated: false }]) {
    const r = await post(app, url + '/send', THO, payload);
    expect(r.statusCode).toBe(409);
    expect(r.json().error).toMatchObject({ code: 'CONFLICT', details: { estimatedResources: e.result.estimatedResources } });
  }
  expect((await app.inject({ url, headers: THO })).json().status).toBe('draft');
  expect((await app.inject({ url: base, headers: THO })).json().status).toBe('surveying');
  expect((await post(app, url + '/send', THO, { acknowledgeEstimated: true })).json().status).toBe('sent');
  const clean = (response: { statusCode: number; body: string }) => {
    expect(response.statusCode).toBe(200);
    expect(response.body).not.toMatch(/price_?basis|price_?note|borrowed_?from|estimated_?resources|Ước tính|Mượn giá|Ghi chú riêng/i);
  };
  for (const path of [url, base + '/quotes', '/v1/quotes', url + '/pdf']) {
    clean(await app.inject({ url: path, headers: KHACH }));
  }
  clean(await post(app, url + '/approve', KHACH));
  for (const headers of [KHACH, THO]) {
    clean(await app.inject({ url: base + '/contract.pdf', headers }));
    clean(await app.inject({ url: url + '/pdf', headers }));
  }
  expect((await app.inject({ url, headers: THO })).json().warnings).toHaveLength(2);
  expect((await app.inject({ url: url + '/verify', headers: KHACH })).json().intact).toBe(true);
  const order = await post(app, base + '/change-orders', THO, {
    reason: 'Thêm aptomat', lines: [{ changeType: 'add', surface: 'other', work: 'BA.18202', quantity: 2 }],
  });
  expect(order.statusCode).toBe(201);
  const change = '/v1/change-orders/' + order.json().id;
  expect((await post(app, change + '/send', THO)).statusCode).toBe(200);
  clean(await app.inject({ url: base + '/change-orders', headers: KHACH }));
  clean(await post(app, change + '/reject', KHACH));
});

import { describe, expect, it, vi } from 'vitest';
import type { Store } from '../src/store/store.js';
import { KHACH, THO, fakeJpeg, multipart, post, setupContract, setupEstimate, testApp, testStore } from './helpers.js';

type App = Awaited<ReturnType<typeof testApp>>;
const other = { 'x-dev-user': 'tho2:contractor' };
const input = { confirmedOn: '2024-02-29', note: 'Khách gọi điện' };
const evidence = { ...input, confirmedBy: 'tho1', confirmedAt: expect.any(String) };

/** F1 [4]: cả hai phía xem được ảnh thu nhỏ và ảnh gốc. */
const photoView = (id: string) => ({ id, thumbUrl: expect.any(String), url: expect.any(String), expiresAt: expect.any(String) });

/** F1 [3]: cả hai yêu cầu phải đọc xong cùng trạng thái cũ trước khi được ghi. */
function waitForBothReads<T>(read: (id: string) => Promise<T>) {
  let release!: () => void;
  const ready = new Promise<void>((resolve) => { release = resolve; });
  let reads = 0;
  return async (id: string) => {
    const value = await read(id);
    if (++reads === 2) release();
    await ready;
    return value;
  };
}

async function sentQuote(app: App, accept = true) {
  const { project, estimate } = await setupEstimate(app, { accept });
  const q = (await post(app, `/v1/projects/${project.id}/quotes`, THO, { estimateId: estimate.id })).json();
  const url = `/v1/quotes/${q.id}`;
  expect((await post(app, url + '/send', THO)).statusCode).toBe(200);
  return { url, id: q.id as string, pid: project.id };
}

async function upload(app: App, pid: string, kind: string) {
  const m = multipart({ kind }, [fakeJpeg(kind)]);
  const r = await app.inject({
    method: 'POST', url: `/v1/projects/${pid}/photos`, headers: { ...THO, ...m.headers }, payload: m.payload,
  });
  expect(r.statusCode).toBe(201);
  return r.json().items[0].id as string;
}

async function pdfBody(app: App, url: string) {
  const r = await app.inject({ url, headers: KHACH });
  expect(r.statusCode).toBe(200);
  return JSON.parse(r.rawPayload.toString().replace(/^%PDF-fake \w+ /, ''));
}

async function checkRoles(app: App, url: string) {
  expect((await post(app, url, THO)).statusCode).toBe(400);
  expect((await post(app, url, KHACH, { onBehalf: input })).statusCode).toBe(400);
  expect((await post(app, url, other, { onBehalf: input })).statusCode).toBe(404);
}

describe('F1 [3]: thợ xác nhận thay khách', () => {
  it('khách chưa nhận lời mời vẫn không xem được dự án sau khi thợ xác nhận thay', async () => {
    const app = await testApp();
    const { url, pid } = await sentQuote(app, false);
    const r = await post(app, url + '/approve', THO, { onBehalf: input });
    expect(r.statusCode).toBe(200);
    expect((await app.inject({ url, headers: KHACH })).statusCode).toBe(404);
    expect((await app.inject({ url: `/v1/projects/${pid}`, headers: KHACH })).statusCode).toBe(404);
  });

  it.runIf(process.env.TEST_STORE === 'postgres')('lỗi tạo nháp hoặc xác nhận tiền phải rollback cả giao dịch', async () => {
    const store = await testStore();
    const app = await testApp({ store });
    const { url, id, pid } = await sentQuote(app);
    const broken: Store = {
      ...store,
      transaction: (fn) => store.transaction(async (s) => {
        s.quotes.create = async () => { throw new Error('Lỗi tạo nháp'); };
        const update = s.milestones.updateIfStatus;
        s.milestones.updateIfStatus = async (mid, expected, patch, onConflict) => {
          if (expected === 'client_paid') throw new Error('Lỗi nhận tiền');
          return update(mid, expected, patch, onConflict);
        };
        return fn(s);
      }),
    };
    const failed = await testApp({ store: broken });
    expect((await post(failed, url + '/revise', THO)).statusCode).toBe(500);
    expect(await store.quotes.get(id)).toMatchObject({ status: 'sent' });
    expect(await store.quotes.listByProject(pid)).toHaveLength(1);
    await post(app, url + '/approve', KHACH);
    const due = (await store.milestones.listByProject(pid)).find((m) => m.status === 'due')!;
    expect((await post(failed, `/v1/milestones/${due.id}/pay`, THO, { onBehalf: input })).statusCode).toBe(500);
    expect(await store.milestones.get(due.id)).toEqual(due);
  });

  it('E5: ghi đúng ai bấm, ngày hệ thống và ngày đồng ý, không đổi snapshot', async () => {
    const store = await testStore();
    const app = await testApp({ store });
    const { url, pid } = await sentQuote(app);
    await checkRoles(app, url + '/approve');
    for (const onBehalf of [
      {}, { confirmedOn: '9999-01-01' }, { confirmedOn: '2025-02-29' }, { ...input, confirmedBy: 'kh1' },
      { ...input, photoIds: [await upload(app, pid, 'payment')] },
    ]) {
      expect((await post(app, url + '/approve', THO, { onBehalf })).statusCode).toBe(400);
    }
    for (const action of ['reject', 'request-revision']) {
      expect((await post(app, url + '/' + action, THO, { onBehalf: input })).statusCode).toBe(403);
    }
    const missing = await post(app, url + '/approve', THO, { onBehalf: { ...input, photoIds: ['missing'] } });
    expect(missing.statusCode).toBe(404);
    const photoIds = [await upload(app, pid, 'handover')];
    const r = await post(app, url + '/approve', THO, { onBehalf: { ...input, photoIds } });
    expect(r.statusCode).toBe(200);
    const q = (await app.inject({ url, headers: KHACH })).json();
    expect(q).toMatchObject({ status: 'approved', approvedBy: 'tho1', onBehalf: { ...evidence, photoIds } });
    expect(q.onBehalf.photos).toEqual(photoIds.map(photoView));
    expect(r.json().onBehalf.photos).toEqual(photoIds.map(photoView));
    expect((await store.quotes.get(q.id))!.onBehalf).not.toHaveProperty('photos');
    for (const path of ['/v1/quotes', `/v1/projects/${pid}/quotes`]) {
      const list = await app.inject({ url: path, headers: THO });
      expect(list.json().items[0].onBehalf.photos).toEqual(photoIds.map(photoView));
    }
    expect(q.approvedAt).toBe(q.onBehalf.confirmedAt);
    expect(q.approvedAt.slice(0, 10)).not.toBe(input.confirmedOn);
    const project = (await app.inject({ url: `/v1/projects/${pid}`, headers: KHACH })).json();
    expect(project.contract.signedAt).toBe(q.approvedAt);
    expect((await app.inject({ url: url + '/verify', headers: KHACH })).json().intact).toBe(true);
    expect((await pdfBody(app, url + '/pdf')).quote.on_behalf).toEqual({ confirmed_on: input.confirmedOn });
    expect((await post(app, url + '/revise', THO)).statusCode).toBe(409);
  });

  it('E1: Sửa bản sent chỉ tạo một nháp, khách vẫn xem được bản cũ nhưng không thể duyệt', async () => {
    const app = await testApp();
    const { url, id, pid } = await sentQuote(app);
    expect((await post(app, url + '/revise', other)).statusCode).toBe(404);
    expect((await post(app, url + '/revise', THO, { estimateId: 'missing' })).statusCode).toBe(404);
    const draft = await post(app, url + '/revise', THO);
    expect(draft.statusCode).toBe(201);
    expect(draft.json()).toMatchObject({ version: 2, previousId: id, status: 'draft' });
    expect((await app.inject({ url, headers: KHACH })).json()).toMatchObject({
      status: 'revision_requested', revisedBy: 'contractor',
    });
    expect((await post(app, url + '/approve', KHACH)).statusCode).toBe(409);
    expect((await post(app, url + '/revise', THO)).statusCode).toBe(409);
    const list = `/v1/projects/${pid}/quotes`;
    expect((await app.inject({ url: list, headers: THO })).json().items).toHaveLength(2);
    expect((await app.inject({ url: list, headers: KHACH })).json().items).toHaveLength(1);
  });

  it('E1/E5: cả hai cùng đọc sent, chỉ một bên duyệt hoặc sửa thành công', async () => {
    const store = await testStore();
    const app = await testApp({ store });
    const { url, pid } = await sentQuote(app);
    const get = store.quotes.get.bind(store.quotes);
    const spy = vi.spyOn(store.quotes, 'get').mockImplementation(waitForBothReads(get));
    const [approval, revision] = await Promise.all([
      post(app, url + '/approve', KHACH), post(app, url + '/revise', THO),
    ]);
    spy.mockRestore();
    expect([[200, 409], [409, 201]]).toContainEqual([approval.statusCode, revision.statusCode]);
    const approved = approval.statusCode === 200;
    const quotes = await store.quotes.listByProject(pid);
    expect(quotes.map((q) => q.status).sort()).toEqual(approved ? ['approved'] : ['draft', 'revision_requested']);
    expect((await store.projects.get(pid))?.status).toBe(approved ? 'contracted' : 'quoted');
    expect(await store.milestones.listByProject(pid)).toHaveLength(approved ? 4 : 0);
  });

  it('E5: hai GET đồng thời cùng thấy báo giá hết hạn, không ghi đè trạng thái mới', async () => {
    const store = await testStore();
    const app = await testApp({ store });
    const { pid, id } = await sentQuote(app);
    await store.quotes.update(id, { validUntil: '2020-01-01T00:00:00.000Z' });
    const list = store.quotes.listByProject.bind(store.quotes);
    vi.spyOn(store.quotes, 'listByProject').mockImplementation(waitForBothReads(list));
    const url = `/v1/projects/${pid}/quotes`;
    const results = await Promise.all([THO, KHACH].map((headers) => app.inject({ url, headers })));
    expect(results.map((r) => r.statusCode)).toEqual([200, 200]);
    for (const r of results) expect(r.json().items).toMatchObject([{ id, status: 'expired' }]);
    expect((await store.quotes.get(id))?.status).toBe('expired');
  });

  it('G1: hai GET đồng thời cùng thấy đợt quá hạn và đợt vừa tới mốc', async () => {
    const store = await testStore();
    const app = await testApp({ store });
    const { project } = await setupContract(app);
    const list = store.milestones.listByProject.bind(store.milestones);
    const first = (await list(project.id)).find((m) => m.seq === 1)!;
    await store.milestones.update(first.id, { dueAt: '2020-01-01T00:00:00.000Z' });
    // Tiến độ đã đạt mốc đợt 2 nhưng chưa chạy evaluate.
    await store.projects.update(project.id, {
      progress: { lines: [{ index: 0, percent: 100 }], overallPct: '50.00', updatedAt: new Date().toISOString() },
    });
    vi.spyOn(store.milestones, 'listByProject').mockImplementation(waitForBothReads(list));
    const url = `/v1/projects/${project.id}/milestones`;
    const results = await Promise.all([THO, KHACH].map((headers) => app.inject({ url, headers })));
    expect(results.map((r) => r.statusCode)).toEqual([200, 200]);
    const saved = (await list(project.id)).sort((a, b) => a.seq - b.seq);
    expect(saved.map((m) => m.status)).toEqual(['overdue', 'due', 'upcoming', 'upcoming']);
    for (const r of results) {
      expect(r.json().items.slice(0, 2)).toMatchObject([
        { status: 'overdue', dueAt: saved[0]!.dueAt },
        { status: 'due', dueAt: saved[1]!.dueAt },
      ]);
    }
  });

  it('G2/G4: thợ phải ghi tiền ở thẻ phát sinh có yêu cầu chuyển khoản, khách vẫn báo đã trả', async () => {
    const store = await testStore();
    const app = await testApp({
      store,
      env: { VIETQR_BANK_BIN: '970422', VIETQR_ACCOUNT_NO: '0123456789', VIETQR_ACCOUNT_NAME: 'Tho' },
    });
    const { project } = await setupContract(app);
    const draft = await post(app, `/v1/projects/${project.id}/change-orders`, THO, {
      kind: 'manual', reason: 'Vận chuyển', amountVnd: 250000,
    });
    const order = (await post(app, `/v1/change-orders/${draft.json().id}/export`, THO)).json();
    expect(order.transferRequestId).toEqual(expect.any(String));
    const request = await store.transferRequests.get(order.transferRequestId);
    const milestone = (await store.milestones.get(request!.milestoneId!))!;
    expect(milestone).toMatchObject({ status: 'due', changeOrderId: order.id });
    const result = await app.inject({ url: `/v1/projects/${project.id}/milestones`, headers: THO });
    expect(result.json().items).toContainEqual(expect.objectContaining({ id: milestone.id, hasTransferRequest: true }));
    const url = `/v1/milestones/${milestone.id}/pay`;
    await checkRoles(app, url);
    const blocked = await post(app, url, THO, { onBehalf: input });
    expect(blocked.statusCode).toBe(409);
    expect(blocked.json().error.message).toContain('thẻ thanh toán phát sinh');
    expect(await store.milestones.get(milestone.id)).toEqual(milestone);
    expect(await store.transferRequests.get(order.transferRequestId)).toEqual(request);
    const paid = await post(app, url, KHACH, { note: 'Đã chuyển' });
    expect(paid.statusCode).toBe(200);
    expect(paid.json()).toMatchObject({ status: 'client_paid', paidNote: 'Đã chuyển' });
    expect(paid.json().onBehalf).toBeUndefined();
  });

  it('F3/G2: phát sinh và thanh toán gắn đúng bằng chứng, đợt chưa tới mốc không được trả', async () => {
    const app = await testApp();
    const { project, roomId, quote } = await setupContract(app);
    const base = `/v1/projects/${project.id}`;
    const handover = await upload(app, project.id, 'handover');
    const payment = await upload(app, project.id, 'payment');
    const payload = (id: string) => ({ onBehalf: { ...input, photoIds: [id] } });
    const co = await post(app, base + '/change-orders', THO, {
      reason: 'Sơn thêm', lines: [{ changeType: 'add', roomId, surface: 'wall', work: 'paint', quantity: '5' }],
    });
    const path = `/v1/change-orders/${co.json().id}`;
    await checkRoles(app, path + '/approve');
    expect((await post(app, path + '/approve', THO, payload(handover))).statusCode).toBe(409);
    await post(app, path + '/send', THO);
    expect((await post(app, path + '/reject', THO, payload(handover))).statusCode).toBe(403);
    expect((await post(app, path + '/approve', THO, payload(payment))).statusCode).toBe(400);
    expect((await post(app, path + '/approve', THO, payload(handover))).statusCode).toBe(200);
    const orders = (await app.inject({ url: base + '/change-orders', headers: KHACH })).json().items;
    expect(orders[0]).toMatchObject({ status: 'approved', onBehalf: { ...evidence, photoIds: [handover] } });
    expect(orders[0].onBehalf.photos).toEqual([photoView(handover)]);
    const list = async () => (await app.inject({ url: base + '/milestones', headers: KHACH })).json().items;
    const ms = await list();
    expect(ms).toHaveLength(5);
    expect(ms[4].hasTransferRequest).toBeUndefined();
    const pay = `/v1/milestones/${ms[0].id}/pay`;
    await checkRoles(app, pay);
    expect((await post(app, `/v1/milestones/${ms[1].id}/pay`, THO, payload(payment))).statusCode).toBe(409);
    expect((await post(app, pay, THO, payload(handover))).statusCode).toBe(400);
    expect((await post(app, pay, THO, payload(payment))).statusCode).toBe(200);
    const paid = (await list())[0];
    expect(paid).toMatchObject({ status: 'confirmed', onBehalf: { ...evidence, photoIds: [payment] } });
    expect(paid.onBehalf.photos).toEqual([photoView(payment)]);
    expect(paid.paidAt).toBe(paid.confirmedAt);
    expect(paid.confirmedAt).toBe(paid.onBehalf.confirmedAt);
    expect((await post(app, pay, KHACH)).statusCode).toBe(409);
    const pdf = await pdfBody(app, base + '/contract.pdf');
    expect(pdf.milestones[0].on_behalf).toEqual({ confirmed_on: input.confirmedOn });
    expect(pdf.change_orders[0].on_behalf).toEqual({ confirmed_on: input.confirmedOn });
    // Phát sinh hạng mục chưa có yêu cầu G4 vẫn cho phép thợ xác nhận thay.
    const extra = await post(app, `/v1/milestones/${ms[4].id}/pay`, THO, payload(payment));
    expect(extra.json()).toMatchObject({ status: 'confirmed', onBehalf: evidence });
    expect((await app.inject({ url: `/v1/quotes/${quote.id}/verify`, headers: KHACH })).json().intact).toBe(true);
  });

  it('H1: phải tới nghiệm thu và đóng mọi lỗi, bảo hành tính theo mốc hệ thống', async () => {
    const app = await testApp();
    const { project } = await setupContract(app);
    const base = `/v1/projects/${project.id}`;
    const url = base + '/handover';
    const photoIds = [await upload(app, project.id, 'handover')];
    const data = { onBehalf: { ...input, photoIds } };
    await checkRoles(app, url);
    expect((await post(app, url, THO, data)).statusCode).toBe(409);
    await app.inject({ method: 'PUT', url: base + '/progress', headers: THO,
      payload: { lines: [{ index: 0, percent: 100 }, { index: 1, percent: 100 }] } });
    const item = await post(app, base + '/punch-items', KHACH, { note: 'Sơn loang' });
    expect((await post(app, url, THO, data)).statusCode).toBe(409);
    const punch = `/v1/punch-items/${item.json().id}`;
    await post(app, punch + '/fix', THO);
    await post(app, punch + '/close', KHACH);
    expect((await post(app, url, THO, data)).statusCode).toBe(200);
    const p = (await app.inject({ url: base, headers: KHACH })).json();
    expect(p).toMatchObject({ status: 'warranty', handoverOnBehalf: { ...evidence, photoIds } });
    expect(p.handoverOnBehalf.photos).toEqual(photoIds.map(photoView));
    expect(p.handedOverAt).toBe(p.handoverOnBehalf.confirmedAt);
    expect(p.warrantyUntil > p.handedOverAt).toBe(true);
    expect((await pdfBody(app, base + '/acceptance.pdf')).handover_on_behalf).toEqual({ confirmed_on: input.confirmedOn });
  });
});

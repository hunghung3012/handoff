import { describe, expect, it } from 'vitest';
import { KHACH, THO, post, setupContract, setupEstimate, testApp } from './helpers.js';

describe('F3: phát sinh', () => {
  it('thêm hạng mục → gửi → khách duyệt → giá trị HĐ tăng + đợt thu riêng', async () => {
    const app = await testApp();
    const { project, roomId } = await setupContract(app);
    const co = await post(app, `/v1/projects/${project.id}/change-orders`, THO, {
      reason: 'Khách muốn sơn thêm tường',
      lines: [{ changeType: 'add', roomId, surface: 'wall', work: 'paint', quantity: '5' }],
    });
    expect(co.statusCode).toBe(201);
    expect(co.json()).toMatchObject({ seq: 1, status: 'draft', deltaVnd: 500000, lines: [{ room: 'Phòng ngủ' }] });

    // Khách không thấy nháp; nháp sửa được.
    expect((await app.inject({ url: `/v1/projects/${project.id}/change-orders`, headers: KHACH })).json().items).toHaveLength(0);
    const upd = await app.inject({
      method: 'PUT', url: `/v1/change-orders/${co.json().id}`, headers: THO,
      payload: { reason: 'Sơn thêm 2 mảng tường', lines: [{ changeType: 'add', roomId, surface: 'wall', work: 'paint', quantity: '8' }] },
    });
    expect(upd.json().deltaVnd).toBe(800000);

    expect((await post(app, `/v1/change-orders/${co.json().id}/send`, THO)).json().status).toBe('sent');
    expect((await post(app, `/v1/change-orders/${co.json().id}/approve`, THO)).statusCode).toBe(403);
    const ok = await post(app, `/v1/change-orders/${co.json().id}/approve`, KHACH, { note: 'OK' });
    expect(ok.json().status).toBe('approved');

    const p = (await app.inject({ url: `/v1/projects/${project.id}`, headers: KHACH })).json();
    expect(p.contract).toMatchObject({ amountVnd: 4848133, changeOrdersVnd: 800000, totalVnd: 5648133 });
    const ms = (await app.inject({ url: `/v1/projects/${project.id}/milestones`, headers: KHACH })).json().items;
    expect(ms.at(-1)).toMatchObject({ name: 'Phát sinh #1', amountVnd: 800000, status: 'due', changeOrderId: co.json().id });

    // Đã duyệt thì không sửa / huỷ.
    expect((await post(app, `/v1/change-orders/${co.json().id}/cancel`, THO)).json().error.code).toBe('INVALID_TRANSITION');
  });

  it('bớt hạng mục → trừ vào đợt chưa trả từ đợt sau về trước, giữ số gốc + lịch sử; tổng đợt = giá trị HĐ', async () => {
    const app = await testApp();
    const { project, roomId } = await setupContract(app);
    const rm = (await post(app, `/v1/projects/${project.id}/change-orders`, THO, {
      reason: 'Bỏ sơn trần', lines: [{ changeType: 'remove', roomId, surface: 'ceiling', work: 'paint', quantity: '12' }],
    })).json();
    await post(app, `/v1/change-orders/${rm.id}/send`, THO);
    const ok = (await post(app, `/v1/change-orders/${rm.id}/approve`, KHACH)).json();
    // Đợt 3 (1.212.033, chưa tới mốc) bị trừ 1.200.000; đợt 1, 2 và giữ BH giữ nguyên.
    expect(ok.deduction).toEqual({ appliedVnd: 1200000, refundVnd: 0, milestones: [{ milestoneId: expect.any(String), seq: 3, amountVnd: -1200000 }] });
    const ms = (await app.inject({ url: `/v1/projects/${project.id}/milestones`, headers: KHACH })).json().items;
    expect(ms.map((m: { amountVnd: number }) => m.amountVnd)).toEqual([1454440, 1939253, 12033, 242407]);
    expect(ms[2]).toMatchObject({ originalAmountVnd: 1212033, status: 'upcoming', adjustments: [{ changeOrderId: rm.id, changeOrderSeq: 1, amountVnd: -1200000 }] });
    const total = (await app.inject({ url: `/v1/projects/${project.id}`, headers: THO })).json().contract.totalVnd;
    expect(ms.reduce((s: number, m: { amountVnd: number }) => s + m.amountVnd, 0)).toBe(total);
  });

  it('giảm nhiều hơn phần chưa trả → các đợt chưa trả về 0 (miễn), đợt đã trả giữ nguyên, phần dư = thợ hoàn', async () => {
    const app = await testApp();
    const { project, roomId } = await setupContract(app);
    let ms = (await app.inject({ url: `/v1/projects/${project.id}/milestones`, headers: KHACH })).json().items;
    await post(app, `/v1/milestones/${ms[0].id}/pay`, KHACH, { note: 'CK' });
    await post(app, `/v1/milestones/${ms[0].id}/confirm`, THO);

    const rm = (await post(app, `/v1/projects/${project.id}/change-orders`, THO, {
      reason: 'Bỏ lát sàn', lines: [{ changeType: 'remove', roomId, surface: 'floor', work: 'tile', quantity: '40' }],
    })).json();
    await post(app, `/v1/change-orders/${rm.id}/send`, THO);
    const ok = (await post(app, `/v1/change-orders/${rm.id}/approve`, KHACH)).json();
    // Chưa trả: 1.939.253 + 1.212.033 + 242.407 = 3.393.693 < 4.000.000 → hoàn 606.307.
    expect(ok.deduction).toMatchObject({ appliedVnd: 3393693, refundVnd: 606307 });
    expect(ok.deduction.milestones.map((m: { seq: number }) => m.seq)).toEqual([3, 2, 4]); // giữ BH trừ sau cùng
    ms = (await app.inject({ url: `/v1/projects/${project.id}/milestones`, headers: KHACH })).json().items;
    expect(ms.map((m: { status: string; amountVnd: number }) => [m.status, m.amountVnd])).toEqual([
      ['confirmed', 1454440], ['waived', 0], ['waived', 0], ['waived', 0],
    ]);
    // Đã trả 1.454.440, HĐ còn 848.133 → khớp phần hoàn.
    expect((await app.inject({ url: `/v1/projects/${project.id}`, headers: THO })).json().contract.totalVnd).toBe(848133);
    // Đợt miễn không trả được nữa.
    expect((await post(app, `/v1/milestones/${ms[1].id}/pay`, KHACH)).json().error.code).toBe('INVALID_TRANSITION');
  });

  it('bớt hạng mục → delta âm, không sinh đợt thu; từ chối / huỷ không đổi HĐ', async () => {
    const app = await testApp();
    const { project, roomId } = await setupContract(app);
    const rm = (await post(app, `/v1/projects/${project.id}/change-orders`, THO, {
      reason: 'Bỏ sơn trần', lines: [{ changeType: 'remove', roomId, surface: 'ceiling', work: 'paint', quantity: '12' }],
    })).json();
    expect(rm.deltaVnd).toBe(-1200000);
    await post(app, `/v1/change-orders/${rm.id}/send`, THO);
    await post(app, `/v1/change-orders/${rm.id}/approve`, KHACH);
    expect((await app.inject({ url: `/v1/projects/${project.id}`, headers: THO })).json().contract.totalVnd).toBe(3648133);
    expect((await app.inject({ url: `/v1/projects/${project.id}/milestones`, headers: THO })).json().items).toHaveLength(4);

    const a = (await post(app, `/v1/projects/${project.id}/change-orders`, THO, {
      reason: 'x', lines: [{ changeType: 'add', surface: 'floor', work: 'tile', quantity: '1', room: 'Ban công' }],
    })).json();
    expect(a.seq).toBe(2);
    await post(app, `/v1/change-orders/${a.id}/send`, THO);
    expect((await post(app, `/v1/change-orders/${a.id}/reject`, KHACH, { note: 'Không cần' })).json().status).toBe('rejected');
    const b = (await post(app, `/v1/projects/${project.id}/change-orders`, THO, {
      reason: 'y', lines: [{ changeType: 'add', surface: 'floor', work: 'tile', quantity: '1' }],
    })).json();
    expect((await post(app, `/v1/change-orders/${b.id}/cancel`, THO)).json().status).toBe('cancelled');
    expect((await app.inject({ url: `/v1/projects/${project.id}`, headers: THO })).json().contract.totalVnd).toBe(3648133);
  });

  it('chưa ký → 409; thiếu lý do → 400', async () => {
    const app = await testApp();
    const { project, roomId } = await setupEstimate(app);
    const r = await post(app, `/v1/projects/${project.id}/change-orders`, THO, {
      reason: 'x', lines: [{ changeType: 'add', roomId, surface: 'floor', work: 'tile', quantity: '1' }],
    });
    expect(r.statusCode).toBe(409);
    const app2 = await testApp();
    const c = await setupContract(app2);
    const noReason = await post(app2, `/v1/projects/${c.project.id}/change-orders`, THO, {
      reason: '', lines: [{ changeType: 'add', surface: 'floor', work: 'tile', quantity: '1' }],
    });
    expect(noReason.statusCode).toBe(400);
  });
});

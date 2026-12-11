import { describe, expect, it } from 'vitest';
import { KHACH, NGUOI_LA, THO, testApp } from './helpers.js';

/** ADR-0003: thợ tạo khách + dự án → khách chấp nhận lời mời mới vào được. */
describe('luồng lời mời', () => {
  it('đi hết luồng A3 → B1 → A5 → A6 → E4', async () => {
    const app = await testApp();

    const client = await app.inject({
      method: 'POST', url: '/v1/clients', headers: THO,
      payload: { name: 'Anh An', phone: '090 123 4567', email: 'AN@example.com' },
    });
    expect(client.statusCode).toBe(201);
    expect(client.json().phoneE164).toBe('+84901234567');

    const dup = await app.inject({
      method: 'POST', url: '/v1/clients', headers: THO, payload: { name: 'Trùng', phone: '0901234567' },
    });
    expect(dup.statusCode).toBe(409);

    const created = await app.inject({
      method: 'POST', url: '/v1/projects', headers: THO,
      payload: { clientId: client.json().id, name: 'Nhà anh An', address: 'Cầu Giấy, Hà Nội', rooms: [{ name: 'Phòng khách' }] },
    });
    expect(created.statusCode).toBe(201);
    const { project, invite } = created.json();
    expect(invite.status).toBe('pending');

    // Khách chưa chấp nhận: không xem được dự án.
    expect((await app.inject({ url: `/v1/projects/${project.id}`, headers: KHACH })).statusCode).toBe(404);

    // Người lạ không thấy và không chấp nhận được lời mời.
    expect((await app.inject({ url: '/v1/invites/mine', headers: NGUOI_LA })).json().items).toHaveLength(0);
    const steal = await app.inject({ method: 'POST', url: `/v1/invites/${invite.id}/accept`, headers: NGUOI_LA });
    expect(steal.statusCode).toBe(403);

    const mine = await app.inject({ url: '/v1/invites/mine', headers: KHACH });
    expect(mine.json().items[0].project.name).toBe('Nhà anh An');

    const accepted = await app.inject({ method: 'POST', url: `/v1/invites/${invite.id}/accept`, headers: KHACH });
    expect(accepted.json().status).toBe('accepted');

    const seen = await app.inject({ url: `/v1/projects/${project.id}`, headers: KHACH });
    expect(seen.statusCode).toBe(200);
    expect((await app.inject({ url: '/v1/projects', headers: KHACH })).json().items).toHaveLength(1);

    // Đã chấp nhận rồi thì không từ chối được nữa.
    const again = await app.inject({ method: 'POST', url: `/v1/invites/${invite.id}/decline`, headers: KHACH });
    expect(again.statusCode).toBe(409);
    expect(again.json().error.code).toBe('INVALID_TRANSITION');
  });

  it('thợ thu hồi rồi mời lại', async () => {
    const app = await testApp();
    const c = await app.inject({ method: 'POST', url: '/v1/clients', headers: THO, payload: { name: 'B', email: 'b@x.vn' } });
    const { invite } = (
      await app.inject({ method: 'POST', url: '/v1/projects', headers: THO, payload: { clientId: c.json().id, name: 'P', address: 'A' } })
    ).json();
    expect((await app.inject({ method: 'POST', url: `/v1/invites/${invite.id}/revoke`, headers: THO })).json().status).toBe('revoked');
    expect((await app.inject({ method: 'POST', url: `/v1/invites/${invite.id}/reinvite`, headers: THO })).json().status).toBe('pending');
  });

  it('khách không gọi được API của thợ', async () => {
    const app = await testApp();
    const r = await app.inject({ method: 'POST', url: '/v1/clients', headers: KHACH, payload: { name: 'x', phone: '0901234567' } });
    expect(r.statusCode).toBe(403);
  });
});

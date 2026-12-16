import { describe, expect, it } from 'vitest';
import { KHACH, THO, post, setupProject, testApp } from './helpers.js';

/** A3 như app cũ: danh bạ khách có địa chỉ, ghi chú, sửa / xoá; khách tự sửa hồ sơ của mình. */
describe('danh bạ khách', () => {
  it('thêm có địa chỉ, sửa, trùng SĐT → 409, xoá khách chưa có dự án', async () => {
    const app = await testApp();
    const a = (await post(app, '/v1/clients', THO, { name: 'Anh Nam', phone: '0912345678', address: '12 Trần Duy Hưng' })).json();
    expect(a).toMatchObject({ address: '12 Trần Duy Hưng', phoneE164: '+84912345678' });
    const b = (await post(app, '/v1/clients', THO, { name: 'Chị Lan', email: 'lan@x.vn' })).json();

    const upd = await app.inject({ method: 'PATCH', url: `/v1/clients/${a.id}`, headers: THO, payload: { name: 'Anh Nam chung cư', note: 'Gọi sau 18h' } });
    expect(upd.json()).toMatchObject({ name: 'Anh Nam chung cư', note: 'Gọi sau 18h', address: '12 Trần Duy Hưng' });

    const dup = await app.inject({ method: 'PATCH', url: `/v1/clients/${b.id}`, headers: THO, payload: { phone: '0912 345 678' } });
    expect(dup.statusCode).toBe(409);
    const none = await app.inject({ method: 'PATCH', url: `/v1/clients/${b.id}`, headers: THO, payload: { email: '' } });
    expect(none.statusCode).toBe(400);

    expect((await app.inject({ method: 'DELETE', url: `/v1/clients/${b.id}`, headers: THO })).statusCode).toBe(204);
    expect((await app.inject({ url: '/v1/clients', headers: THO })).json().items).toHaveLength(1);
  });

  it('khách có dự án không xoá được; đổi SĐT thì lời mời đang chờ đổi theo', async () => {
    const app = await testApp();
    const { project, client } = await setupProject(app, { accept: false });
    expect((await app.inject({ method: 'DELETE', url: `/v1/clients/${client.id}`, headers: THO })).statusCode).toBe(409);
    await app.inject({ method: 'PATCH', url: `/v1/clients/${client.id}`, headers: THO, payload: { phone: '0987654321' } });
    const inv = (await app.inject({ url: `/v1/projects/${project.id}/invites`, headers: THO })).json().items[0];
    expect(inv).toMatchObject({ status: 'pending', phoneE164: '+84987654321' });
  });

  it('khách tự sửa tên thật + địa chỉ; thợ thấy kèm trong danh bạ', async () => {
    const app = await testApp();
    const { client } = await setupProject(app);
    const me = await app.inject({ method: 'PUT', url: '/v1/me/client-profile', headers: KHACH, payload: { displayName: 'Nguyễn Văn Nam', address: 'Cầu Giấy' } });
    expect(me.json()).toMatchObject({ displayName: 'Nguyễn Văn Nam', address: 'Cầu Giấy' });
    expect((await app.inject({ url: '/v1/me/client-profile', headers: KHACH })).json().displayName).toBe('Nguyễn Văn Nam');
    expect((await app.inject({ url: `/v1/clients/${client.id}`, headers: THO })).json()).toMatchObject({ selfName: 'Nguyễn Văn Nam', selfAddress: 'Cầu Giấy' });
    expect((await app.inject({ method: 'PUT', url: '/v1/me/client-profile', headers: THO, payload: { displayName: 'x' } })).statusCode).toBe(403);
  });
});

import { describe, expect, it } from 'vitest';
import { THO, testApp } from './helpers.js';

const FIREBASE = { AUTH_MODE: 'firebase' };
const bearer = (t: string) => ({ authorization: `Bearer ${t}` });

describe('A1, A4: đăng nhập Firebase + công tắc đăng nhập ảo', () => {
  it('config công khai cho app biết chế độ', async () => {
    expect((await (await testApp()).inject({ url: '/v1/auth/config' })).json()).toEqual({ mode: 'dev', allowDevLogin: true });
    const fb = await testApp({ env: FIREBASE });
    expect((await fb.inject({ url: '/v1/auth/config' })).json()).toEqual({ mode: 'firebase', allowDevLogin: false });
    const fbDev = await testApp({ env: { ...FIREBASE, ALLOW_DEV_LOGIN: 'true' } });
    expect((await fbDev.inject({ url: '/v1/auth/config' })).json().allowDevLogin).toBe(true);
  });

  it('production (firebase, ALLOW_DEV_LOGIN mặc định) chặn X-Dev-User', async () => {
    const app = await testApp({ env: FIREBASE });
    const r = await app.inject({ url: '/v1/projects', headers: THO });
    expect(r.statusCode).toBe(401);
    expect(r.json().error.message).toContain('ALLOW_DEV_LOGIN');
    const allowed = await testApp({ env: { ...FIREBASE, ALLOW_DEV_LOGIN: 'true' } });
    expect((await allowed.inject({ url: '/v1/projects', headers: THO })).statusCode).toBe(200);
  });

  it('lần đầu đăng nhập: chưa có vai trò → ROLE_REQUIRED, chọn vai trò 1 lần, sau đó dùng API theo vai trò', async () => {
    const app = await testApp({ env: FIREBASE });
    const tho = bearer('tok:fbTho:+84912345678');
    expect((await app.inject({ url: '/v1/me', headers: tho })).json()).toMatchObject({ uid: 'fbTho', role: null, phone: '+84912345678' });
    const blocked = await app.inject({ url: '/v1/projects', headers: tho });
    expect(blocked.statusCode).toBe(403);
    expect(blocked.json().error.code).toBe('ROLE_REQUIRED');

    const reg = await app.inject({ method: 'POST', url: '/v1/auth/register', headers: tho, payload: { role: 'contractor', displayName: 'Thợ A' } });
    expect(reg.statusCode).toBe(201);
    expect(reg.json()).toMatchObject({ id: 'fbTho', role: 'contractor', phoneE164: '+84912345678' });
    expect((await app.inject({ method: 'POST', url: '/v1/auth/register', headers: tho, payload: { role: 'client' } })).statusCode).toBe(409);
    expect((await app.inject({ url: '/v1/me', headers: tho })).json().role).toBe('contractor');

    // Thợ tạo khách theo SĐT; khách đăng nhập bằng OTP SĐT đó thấy lời mời và chấp nhận.
    const c = await app.inject({ method: 'POST', url: '/v1/clients', headers: tho, payload: { name: 'An', phone: '0901234567' } });
    const p = (await app.inject({ method: 'POST', url: '/v1/projects', headers: tho, payload: { clientId: c.json().id, name: 'P', address: 'A' } })).json();
    const kh = bearer('tok:fbKhach:+84901234567');
    await app.inject({ method: 'POST', url: '/v1/auth/register', headers: kh, payload: { role: 'client' } });
    const mine = await app.inject({ url: '/v1/invites/mine', headers: kh });
    expect(mine.json().items[0].id).toBe(p.invite.id);
    expect((await app.inject({ method: 'POST', url: `/v1/invites/${p.invite.id}/accept`, headers: kh })).json().status).toBe('accepted');

    // Khách phải đăng nhập bằng SĐT; thợ được dùng Google.
    const googleKhach = bearer('tok:gK::kh@gmail.com:google.com');
    const denied = await app.inject({ method: 'POST', url: '/v1/auth/register', headers: googleKhach, payload: { role: 'client' } });
    expect(denied.statusCode).toBe(403);
    expect(denied.json().error.message).toContain('số điện thoại');
    const googleTho = bearer('tok:gT::tho@gmail.com:google.com');
    expect((await app.inject({ method: 'POST', url: '/v1/auth/register', headers: googleTho, payload: { role: 'contractor' } })).json()).toMatchObject({ role: 'contractor', emailLower: 'tho@gmail.com' });
    const pwd = bearer('tok:pw::x@y.vn:password');
    expect((await app.inject({ method: 'POST', url: '/v1/auth/register', headers: pwd, payload: { role: 'contractor' } })).statusCode).toBe(403);

    // Không cho tự đăng ký admin; token sai → 401; không token → 401.
    const other = bearer('tok:fbX');
    expect((await app.inject({ method: 'POST', url: '/v1/auth/register', headers: other, payload: { role: 'admin' } })).statusCode).toBe(400);
    expect((await app.inject({ url: '/v1/me', headers: bearer('sai') })).statusCode).toBe(401);
    expect((await app.inject({ url: '/v1/projects' })).statusCode).toBe(401);
  });
});

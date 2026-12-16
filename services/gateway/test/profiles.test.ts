import { describe, expect, it } from 'vitest';
import { KHACH, NGUOI_LA, THO, multipart, setupContract, setupProject, testApp } from './helpers.js';

const fakePng = () => Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2, 3]);

describe('A2: hồ sơ thợ', () => {
  it('lưu hồ sơ, logo; khách thấy thẻ thợ; PDF in hồ sơ thay uid', async () => {
    const app = await testApp();
    expect((await app.inject({ url: '/v1/me/profile', headers: THO })).statusCode).toBe(404);
    const noLogoYet = multipart({}, [fakePng()]);
    expect((await app.inject({ method: 'POST', url: '/v1/me/profile/logo', headers: { ...THO, ...noLogoYet.headers }, payload: noLogoYet.payload })).statusCode).toBe(409);

    const put = await app.inject({
      method: 'PUT', url: '/v1/me/profile', headers: THO,
      payload: { displayName: 'Nguyễn Văn Thợ', phone: '0912 345 678', email: 'Tho@Example.com', companyName: 'Hoàn thiện Thợ Giỏi', address: 'Hà Đông, Hà Nội', taxCode: '0101234567' },
    });
    expect(put.statusCode).toBe(200);
    expect(put.json()).toMatchObject({ id: 'tho1', phoneE164: '+84912345678', emailLower: 'tho@example.com' });

    const logo = multipart({}, [fakePng()]);
    const lr = await app.inject({ method: 'POST', url: '/v1/me/profile/logo', headers: { ...THO, ...logo.headers }, payload: logo.payload });
    expect(lr.json().logo).toMatchObject({ format: 'png' });
    expect(lr.json().logoUrl).toMatch(/^fake:\/\//);
    // Sửa hồ sơ không làm mất logo.
    const again = await app.inject({ method: 'PUT', url: '/v1/me/profile', headers: THO, payload: { displayName: 'Nguyễn Văn Thợ' } });
    expect(again.json().logo).toBeTruthy();
    expect(again.json().companyName).toBeUndefined();

    const bad = multipart({}, [Buffer.from('không phải ảnh')]);
    expect((await app.inject({ method: 'POST', url: '/v1/me/profile/logo', headers: { ...THO, ...bad.headers }, payload: bad.payload })).statusCode).toBe(400);
    expect((await app.inject({ method: 'PUT', url: '/v1/me/profile', headers: THO, payload: { displayName: 'x', taxCode: '12' } })).statusCode).toBe(400);
    expect((await app.inject({ url: '/v1/me/profile', headers: KHACH })).statusCode).toBe(403);

    const { project } = await setupContract(app);
    const card = await app.inject({ url: `/v1/projects/${project.id}/contractor`, headers: KHACH });
    // PUT là thay toàn bộ hồ sơ: lần PUT thứ 2 chỉ còn tên.
    expect(card.json()).toMatchObject({ displayName: 'Nguyễn Văn Thợ' });
    expect(card.json().phoneE164).toBeUndefined();
    expect((await app.inject({ url: `/v1/projects/${project.id}/contractor`, headers: NGUOI_LA })).statusCode).toBe(404);

    await app.inject({ method: 'PUT', url: '/v1/me/profile', headers: THO, payload: { displayName: 'Nguyễn Văn Thợ', companyName: 'Hoàn thiện Thợ Giỏi', taxCode: '0101234567' } });
    const pdf = await app.inject({ url: `/v1/projects/${project.id}/contract.pdf`, headers: KHACH });
    const sent = JSON.parse(pdf.rawPayload.toString().replace(/^%PDF-fake \w+ /, ''));
    expect(sent.contractor).toMatchObject({ name: 'Hoàn thiện Thợ Giỏi', representative: 'Nguyễn Văn Thợ', tax_code: '0101234567' });
    expect(sent.contractor.logo_url).toMatch(/^fake:\/\//);
  });
});

describe('A2: khu vực giá + chuyên môn', () => {
  it('lựa chọn từ estimator; lưu khu vực + chuyên môn; dự án mới lấy khu vực của thợ; khách thấy chuyên môn', async () => {
    const app = await testApp();
    const opts = (await app.inject({ url: '/v1/profile-options', headers: THO })).json();
    expect(opts.regions.map((r: { id: string }) => r.id)).toEqual(['ha-noi', 'da-nang']);
    expect(opts.specialties.find((s: { id: string }) => s.id === 'tiling').name).toBe('Ốp lát gạch, đá');

    const put = (body: object) => app.inject({ method: 'PUT', url: '/v1/me/profile', headers: THO, payload: { displayName: 'Thợ Hùng', ...body } });
    expect((await put({ priceRegion: 'sai-gon' })).statusCode).toBe(400);
    expect((await put({ specialties: ['bay-lam'] })).statusCode).toBe(400);
    const ok = await put({ priceRegion: 'da-nang', specialties: ['tiling', 'painting', 'tiling'] });
    expect(ok.json()).toMatchObject({ priceRegion: 'da-nang', specialties: ['tiling', 'painting'] });

    const { project } = await setupProject(app);
    expect((await app.inject({ url: `/v1/projects/${project.id}`, headers: THO })).json().region).toBe('da-nang');
    const card = (await app.inject({ url: `/v1/projects/${project.id}/contractor`, headers: KHACH })).json();
    expect(card.specialties).toEqual(['tiling', 'painting']);

    // Bỏ chuyên môn → lưu rỗng.
    expect((await put({ priceRegion: 'da-nang' })).json().specialties).toEqual([]);
  });
});

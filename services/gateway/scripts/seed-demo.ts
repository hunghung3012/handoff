/**
 * Dựng 1 dự án mẫu đầy đủ QUA API gateway đang chạy (đi đúng luồng nghiệp vụ, không ghi thẳng DB):
 * khách → dự án → khách chấp nhận → 2 ảnh phong2 lên Cloudinary → MoGe đo → thợ xác nhận (số thước)
 * → dự toán 4 hạng mục → báo giá → gửi → khách duyệt → lịch đợt thanh toán.
 *
 *   pnpm seed:demo <thư mục ảnh phong2>      (cần ./scripts/dev.ps1 đang chạy, AUTH_MODE=dev)
 *
 * Tài khoản dev: thợ "tho1", khách "kh1" SĐT 0901234567. Chạy lại được: khách trùng thì dùng lại.
 */
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

const BASE = process.env.GATEWAY_URL ?? 'http://localhost:8080';
const THO = { 'x-dev-user': 'tho1:contractor' };
const KHACH = { 'x-dev-user': 'kh1:client:0901234567' };
const dir = process.argv[2];
if (!dir) throw new Error('Cần thư mục chứa IMG_5111.HEIC và IMG_5114.HEIC');

async function api<T = any>(method: string, path: string, headers: Record<string, string>, body?: unknown): Promise<T> {
  const res = await fetch(`${BASE}${path}`, {
    method,
    headers: { ...headers, ...(body !== undefined ? { 'content-type': 'application/json' } : {}) },
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const json = (await res.json()) as any;
  if (!res.ok && !(res.status === 409 && json?.error?.details?.clientId)) {
    throw new Error(`${method} ${path} → ${res.status}: ${JSON.stringify(json?.error ?? json)}`);
  }
  return json as T;
}

const step = (s: string) => console.log(`• ${s}`);

const c = await api('POST', '/v1/clients', THO, { name: 'Anh An', phone: '0901234567', email: 'an@example.com' });
const clientId: string = c.id ?? c.error.details.clientId;
step(`khách ${clientId}`);

const { project, invite } = await api('POST', '/v1/projects', THO, {
  clientId,
  name: process.env.SEED_NAME ?? 'Nhà anh An – phòng ngủ (mẫu)',
  address: 'Cầu Giấy, Hà Nội',
  region: 'ha-noi',
  rooms: [{ name: 'Phòng ngủ (phong2)', kind: 'bedroom' }],
});
await api('POST', `/v1/invites/${invite.id}/accept`, KHACH, {});
const roomId: string = project.rooms[0].id;
step(`dự án ${project.id}, khách đã chấp nhận lời mời`);

const form = new FormData();
form.set('kind', 'measure');
form.set('roomId', roomId);
for (const f of ['IMG_5111.HEIC', 'IMG_5114.HEIC']) {
  form.append('file', new Blob([readFileSync(join(dir, f))], { type: 'image/heic' }), f);
}
const up = await fetch(`${BASE}/v1/projects/${project.id}/photos`, { method: 'POST', headers: THO, body: form });
const photos = ((await up.json()) as any).items as { id: string }[];
if (!up.ok || photos.length !== 2) throw new Error(`tải ảnh lỗi: ${up.status}`);
step('2 ảnh đã lên Cloudinary');

let m = await api('POST', `/v1/projects/${project.id}/rooms/${roomId}/measurements/photo`, THO, {
  photoIds: photos.map((p) => p.id),
  scale: { knownLengthM: 2.73, knownSide: 'dai' },
});
while (m.status === 'processing') {
  await new Promise((r) => setTimeout(r, 3000));
  m = await api('GET', `/v1/measurements/${m.id}`, THO);
}
if (m.status !== 'awaiting_confirmation') throw new Error(`đo lỗi: ${m.error}`);
step(`MoGe đo ${m.lengthM} × ${m.widthM} × ${m.heightM} m`);
m = await api('POST', `/v1/measurements/${m.id}/confirm`, THO, {
  widthM: '2.42',
  heightM: '2.27',
  openings: [{ name: 'cửa đi', widthM: '0.8', heightM: '2.1', count: 1 }],
});
step(`thợ xác nhận theo thước: sàn ${m.areas.floorM2} m², tường ${m.areas.wallNetM2} m²`);

const est = await api('POST', `/v1/projects/${project.id}/estimates`, THO, {
  items: [
    { roomId, surface: 'floor', work: 'tile' },
    { roomId, surface: 'wall', work: 'putty' },
    { roomId, surface: 'wall', work: 'paint' },
    { roomId, surface: 'ceiling', work: 'paint' },
  ],
});
step(`dự toán ${est.result.totals.total.median.toLocaleString('vi-VN')} đ`);

const q = await api('POST', `/v1/projects/${project.id}/quotes`, THO, { estimateId: est.id });
await api('POST', `/v1/quotes/${q.id}/send`, THO, {});
await api('POST', `/v1/quotes/${q.id}/approve`, KHACH, { note: 'Đồng ý (dữ liệu mẫu)' });
const ms = (await api('GET', `/v1/projects/${project.id}/milestones`, KHACH)).items as any[];
step(`báo giá v${q.version} đã duyệt, ${ms.length} đợt thanh toán`);
console.log(`Xong. Dự án mẫu: ${project.id}`);

/**
 * C1: dựng 1 dự án mẫu ĐÃ CHỌN VẬT LIỆU qua API gateway đang chạy (đúng luồng, không ghi thẳng DB):
 * khách → dự án → khách chấp nhận → số đo nhập tay + xác nhận → 1 vật liệu thợ tự nhập → chọn sản phẩm công bố giá
 * cho từng hạng mục → dự toán → báo giá → gửi (CHƯA duyệt, để còn đổi vật liệu được).
 *
 *   pnpm seed:materials       (cần ./scripts/dev.ps1 đang chạy, đăng nhập ảo bật)
 *
 * Tài khoản ảo: thợ "tho1", khách "kh1" SĐT 0901234567. Chạy lại được (khách trùng thì dùng lại; vật liệu tự nhập
 * cùng tên thì dùng lại).
 */
const BASE = process.env.GATEWAY_URL ?? 'http://localhost:8080';
const THO = { 'x-dev-user': 'tho1:contractor' };
const KHACH = { 'x-dev-user': 'kh1:client:0901234567' };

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
const vnd = (n: number) => `${n.toLocaleString('vi-VN')} đ`;

/** Sản phẩm công bố đã kiểm chứng, chọn được, gần trung vị nhóm nhất (catalog API đã sắp: kiểm chứng trước). */
async function pick(resourceId: string, q?: string) {
  const qs = new URLSearchParams({ resourceId, selectable: 'true', pageSize: '50', ...(q ? { q } : {}) });
  const r = await api('GET', `/v1/catalog/materials?${qs}`, THO);
  const cats = (await api('GET', '/v1/catalog/categories', THO)).items as any[];
  const median = cats.find((c) => c.resourceId === resourceId)?.groupPrice?.median ?? 0;
  const ok = (r.items as any[]).filter((m) => m.verified && m.selectable);
  if (!ok.length) throw new Error(`Không có sản phẩm chọn được cho ${resourceId}`);
  return ok.reduce((a, b) => (Math.abs(b.unitPrice - median) < Math.abs(a.unitPrice - median) ? b : a));
}

const c = await api('POST', '/v1/clients', THO, { name: 'Anh An', phone: '0901234567', email: 'an@example.com' });
const clientId: string = c.id ?? c.error.details.clientId;

const { project, invite } = await api('POST', '/v1/projects', THO, {
  clientId,
  name: process.env.SEED_NAME ?? 'Nhà anh An – phòng khách (mẫu chọn vật liệu)',
  address: 'Cầu Giấy, Hà Nội',
  region: 'ha-noi',
  rooms: [{ name: 'Phòng khách', kind: 'living' }],
});
await api('POST', `/v1/invites/${invite.id}/accept`, KHACH, {});
const roomId: string = project.rooms[0].id;
step(`dự án ${project.id}, khách đã chấp nhận lời mời`);

let m = await api('POST', `/v1/projects/${project.id}/rooms/${roomId}/measurements`, THO, {
  lengthM: '4.2', widthM: '3.6', heightM: '3.0',
});
m = await api('POST', `/v1/measurements/${m.id}/confirm`, THO, {
  openings: [{ name: 'cửa đi', widthM: '0.9', heightM: '2.2', count: 1 }, { name: 'cửa sổ', widthM: '1.2', heightM: '1.4', count: 1 }],
});
step(`số đo tay đã xác nhận: sàn ${m.areas.floorM2} m², tường ${m.areas.wallNetM2} m²`);

// Vật liệu thợ tự nhập (giá đại lý) cho sơn trần.
const mine = ((await api('GET', '/v1/me/materials', THO)).items as any[]).find((x) => x.name === 'Sơn trần siêu trắng (giá đại lý)')
  ?? (await api('POST', '/v1/me/materials', THO, {
    categoryId: 'son-noi-that', name: 'Sơn trần siêu trắng (giá đại lý)', brand: 'Đại lý Cầu Giấy',
    spec: 'Thùng 18 L', unitPriceVnd: 98000, note: 'Báo giá đại lý ngày 15/12/2026',
  }));
step(`vật liệu tự nhập: ${mine.name} ${vnd(mine.unitPriceVnd)}/${mine.unit}`);

const tile = await pick('tile_floor', '60');
const putty = await pick('putty_interior');
const primer = await pick('primer_interior');
const paint = await pick('paint_interior');
for (const x of [tile, putty, primer, paint]) step(`chọn ${x.name} — ${vnd(x.unitPrice)}/${x.unit} (${x.source.label})`);

const est = await api('POST', `/v1/projects/${project.id}/estimates`, THO, {
  items: [
    { roomId, surface: 'floor', work: 'tile', materials: { tile_floor: { materialId: tile.id } } },
    { roomId, surface: 'wall', work: 'putty', materials: { putty_interior: { materialId: putty.id } } },
    { roomId, surface: 'wall', work: 'paint', materials: { primer_interior: { materialId: primer.id }, paint_interior: { materialId: paint.id } } },
    { roomId, surface: 'ceiling', work: 'paint', materials: { paint_interior: { contractorMaterialId: mine.id } } },
  ],
});
for (const l of est.result.lines as any[]) {
  for (const r of l.resources as any[]) {
    if (r.material) step(`  ${l.room} · ${l.surface}:${l.work} → ${r.material.name}: chênh so với trung vị ${vnd(r.material.diffVsMedian ?? 0)}`);
  }
}
step(`dự toán ${vnd(est.result.totals.total.median)}`);

const q = await api('POST', `/v1/projects/${project.id}/quotes`, THO, { estimateId: est.id });
await api('POST', `/v1/quotes/${q.id}/send`, THO, {});
step(`báo giá v${q.version} đã gửi khách (chưa duyệt): ${q.lines.map((l: any) => l.materials?.map((x: any) => x.name).join(' + ')).join(' | ')}`);
console.log(`Xong. Dự án mẫu: ${project.id}`);

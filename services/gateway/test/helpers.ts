import type { MarketPriceProvider } from '../src/market/index.js';
import { createHash, randomUUID } from 'node:crypto';
import { existsSync } from 'node:fs';
import { afterAll } from 'vitest';
import { buildApp } from '../src/app.js';
import { createMemoryStore } from '../src/store/memory-store.js';
import { createPgStore, dropSchema, type PgStore } from '../src/store/pg/pg-store.js';
import type { Store } from '../src/store/store.js';
import type { PythonServices } from '../src/clients/python.js';
import { loadConfig } from '../src/config.js';
import type { GeoProvider } from '../src/geo/index.js';
import type { ShopSearchProvider } from '../src/shops/index.js';
import { AppError } from '../src/shared/errors.js';
import type { TokenVerifier } from '../src/shared/token-verifier.js';

/**
 * Verifier giả cho AUTH_MODE=firebase: token 'tok:<uid>[:<phone>][:<email>][:<provider>]'; khác → 401.
 * provider mặc định: 'phone' nếu có SĐT, không thì 'google.com'.
 */
export const fakeVerifier: TokenVerifier = {
  async verify(token) {
    const [tag, uid, phone, email, provider] = token.split(':');
    if (tag !== 'tok' || !uid) throw new AppError('UNAUTHORIZED', 'Token không hợp lệ');
    return {
      uid, ...(phone ? { phone } : {}), ...(email ? { email } : {}),
      provider: provider || (phone ? 'phone' : 'google.com'),
    };
  },
};

/** GeoProvider giả: dò ngược trả địa chỉ theo toạ độ, tìm kiếm trả 1 điểm ở Cầu Giấy. */
export const fakeGeo: GeoProvider = {
  name: 'fake',
  reverse: async ({ lat, lng }) => ({ lat, lng, addressText: `Gần ${lat.toFixed(4)}, ${lng.toFixed(4)}, Cầu Giấy, Hà Nội`, provider: 'fake' }),
  search: async (q) => [{ lat: 21.0362, lng: 105.7906, addressText: `${q}, Cầu Giấy, Hà Nội`, placeId: 'fake:1', provider: 'fake' }],
};

/** F1 [6]: lịch giả dùng ngày liên tiếp để kiểm đường đi dữ liệu. Quy tắc ngày nghỉ test ở estimator. */
function offsetDate(day: string, count: number) {
  const date = new Date(day);
  date.setUTCDate(date.getUTCDate() + count);
  return date.toISOString().slice(0, 10);
}

export const fakePython: PythonServices = {
  schedulePlan: async (body) => {
    const lines = new Map(body.lines.map((l) => ['line:' + l.index, l]));
    const free = new Map(body.free_tasks.map((t) => ['free:' + t.id, t]));
    let start = body.start_date;
    const tasks = (body.order ?? [...lines.keys(), ...free.keys()]).map((ref) => {
      const line = lines.get(ref);
      const labor = line?.labor.find((r) => r.unit === 'cong' || r.unit === 'công');
      const manual = line?.days ?? free.get(ref)?.days;
      const work_days = manual ?? (labor ? 2 : 1);
      const end = offsetDate(start, work_days - 1);
      const task = { ref, start, end, work_days, labor_cong: line ? String(labor?.quantity ?? '0') : null,
        basis: manual ? 'manual' as const : labor ? 'norm' as const : 'default' as const };
      start = offsetDate(end, 1);
      return task;
    });
    return { tasks, end_date: tasks.at(-1)!.end };
  },
  scheduleShift: async ({ tasks, changed_ref, new_end }) => {
    const old = tasks.find((t) => t.ref === changed_ref)!.end;
    const days = (Date.parse(new_end) - Date.parse(old)) / 86400000;
    return { tasks: tasks.filter((t) => days > 0 && t.start >= old && t.end > old && !t.done && t.percent < 100)
      .map((t) => ({ ref: t.ref, start: offsetDate(t.start, days), end: offsetDate(t.end, days) })) };
  },
  estimatorHealth: async () => ({ status: 'ok' }),
  visionHealth: async () => {
    throw new Error('down');
  },
  // Giả estimator: mỗi dòng 100.000đ/đơn vị khối lượng; tổng cố định để test luồng, không test công thức.
  quoteCalc: async (body) => {
    type Choice = { material_id?: string; custom?: { name: string; note?: string | null } };
    const b = body as { region?: string; items: { room: string; surface: string; work: string; quantity: string; price_overrides?: object; materials?: Record<string, Choice> }[]; markup?: object };
    const m3 = (x: number) => ({ min: Math.round(x * 0.8), median: Math.round(x), max: Math.round(x * 1.5) });
    return {
      echoed: body,
      region: b.region ?? 'da-nang',
      period: '2026Q1',
      lines: b.items.map((it) => ({
        room: it.room, surface: it.surface, work: it.work, norm_code: it.work === 'tile' ? 'AK.51240' : it.work, norm_name: 'test',
        quantity: it.quantity, unit: 'm2', direct_cost: m3(Number(it.quantity) * 100000),
        // Như estimator: tài nguyên có vật liệu đã chọn mang theo `material` (giá thật do estimator tính).
        resources: Object.entries(it.materials ?? {}).map(([id, c]) => ({
          id, kind: 'material',
          material: c.custom
            ? { id: null, name: c.custom.name, custom: true, source: `Giá thợ nhập${c.custom.note ? `: ${c.custom.note}` : ''}`, verified: false, category: 'Gạch lát nền', unit_price: 1 }
            : { id: c.material_id, name: `SP ${c.material_id}`, brand: 'NPG', size_label: '600x600 mm', custom: false, source: 'Công bố giá MẪU, tr. 1', verified: true, category: 'Gạch lát nền', unit_price: 1 },
        })),
      })),
      totals: { direct: m3(1), overhead: m3(1), profit: m3(1), pre_tax: m3(1), vat: m3(1), total: { min: 4000000, median: 4848133, max: 7000000 } },
      markup: { overhead_pct: '10', profit_pct: '8', vat_pct: '10' },
      stale_prices: true,
      warnings: ['giả'],
    };
  },
  // Như estimator: làm tròn từng đợt, đợt cuối nhận phần dư.
  paymentsSchedule: async ({ total_vnd, percents }) => {
    const a = percents.slice(0, -1).map((p) => Math.round((total_vnd * Number(p)) / 100));
    return { amounts_vnd: [...a, total_vnd - a.reduce((s, x) => s + x, 0)] };
  },
  // Như estimator /payments/deduct: trừ lần lượt, mỗi đợt ≥ 0, còn lại = hoàn khách.
  paymentsDeduct: async ({ amounts_vnd, deduct_vnd }) => {
    let left = deduct_vnd;
    const taken = amounts_vnd.map((a) => {
      const t = Math.min(a, left);
      left -= t;
      return t;
    });
    return { amounts_vnd: amounts_vnd.map((a, i) => a - taken[i]!), deducted_vnd: taken, remaining_vnd: left };
  },
  // Số 13: file test là JSON mô tả kết quả mong muốn (không đọc Excel thật ở gateway).
  materialImportTemplate: async () => ({ data: Buffer.from('PK-fake-xlsx'), contentType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' }),
  materialImportParse: async ({ file_b64 }) => {
    const j = JSON.parse(Buffer.from(file_b64, 'base64').toString('utf8')) as { rows?: object[]; errors?: object[]; bad?: string };
    if (j.bad) throw new AppError('VALIDATION_ERROR', j.bad);
    return { kind: 'xlsx', sheet: 'Vật liệu', rows: j.rows ?? [], errors: j.errors ?? [] };
  },
  // C6 [5b]: giả assistant đọc ảnh: 1 bảng 2 dòng, 1 ô không chắc.
  assistantReadImageTable: async ({ filename }) => ({
    kind: 'image', truncated: false, model: 'fake:1', note: null,
    sheets: [{ name: 'Ảnh', rows: [['Tên hàng', 'Đơn giá'], [`Gạch từ ${filename}`, '185.000']], row_numbers: [1, 2], uncertain: [[1, 1]] }],
  }),
  materialImportExtract: async ({ file_b64 }) => {
    const j = JSON.parse(Buffer.from(file_b64, 'base64').toString('utf8')) as { sheets: object[] };
    return { kind: 'xlsx', sheets: j.sheets, truncated: false };
  },
  // Như estimator /materials/import/apply (rút gọn): cột name + unit_price, nhóm chung, giá 'user' phải có trong tin nhắn.
  materialImportApply: async (body) => {
    type M = { sheet: string; first_row: number; last_row?: number; columns: Record<string, number>; category_id?: string };
    const b = body as { document: { sheets: { name: string; rows: string[][] }[] }; mappings: M[]; patches: { ref: string; field: string; value?: string; price_source?: string }[]; excluded: string[]; user_texts: string[] };
    const rows = [];
    for (const m of b.mappings) {
      const sh = b.document.sheets.find((x) => x.name === m.sheet)!;
      for (let n = m.first_row; n <= (m.last_row ?? sh.rows.length); n++) {
        const ref = `${sh.name}!R${n}`;
        if (b.excluded.includes(ref)) continue;
        const r = sh.rows[n - 1]!;
        let price: number | null = Number(String(r[m.columns.unit_price!] ?? '').replace(/\D/g, '')) || null;
        let source: string | null = price ? 'document' : null;
        const notes: string[] = [];
        for (const p of b.patches.filter((x) => x.ref === ref && x.field === 'unit_price_vnd')) {
          if (p.price_source === 'user' && b.user_texts.some((t) => t.replace(/\D/g, '').includes(String(p.value)))) {
            price = Number(p.value);
            source = 'user';
          } else notes.push('bỏ giá không có nguồn');
        }
        const issues = [...(m.category_id ? [] : ['Chưa xác định được nhóm vật liệu']), ...(price ? [] : ['Thiếu đơn giá'])];
        rows.push({ ref, name: r[m.columns.name!], category_id: m.category_id ?? null, unit: 'm2', unit_price_vnd: price,
          price_source: source, price_ref: null, ai_filled: m.category_id ? ['category_id'] : [], issues, notes, ok: issues.length === 0 });
      }
    }
    return { rows, total: rows.length, ok: rows.filter((r) => r.ok).length };
  },
  assistantMaterialImport: async () => ({ message: '(giả) đã đọc file', questions: [], mappings: [], patches: [], excluded: [], ready: false, dropped: [], prompt_version: 'material-import/1.0.0', model: 'fake:fake-1', tool_calls: 0 }),
  // Như estimator /payments/reconcile.
  paymentsReconcile: async ({ requested_vnd, received_vnd }) => {
    const got = received_vnd.reduce((s, x) => s + x, 0);
    const d = got - requested_vnd;
    const status = got === 0 ? 'unpaid' : d < 0 ? 'partial' : d === 0 ? 'paid' : 'overpaid';
    return { received_vnd: got, remaining_vnd: Math.max(-d, 0), over_vnd: Math.max(d, 0), status };
  },
  progressOverall: async ({ lines }) => {
    const w = lines.reduce((s, l) => s + l.weight_vnd, 0);
    const pct = lines.reduce((s, l) => s + l.weight_vnd * Number(l.percent), 0) / w;
    return { overall_pct: pct.toFixed(2) };
  },
  contractValue: async ({ base_vnd, change_orders_vnd }) => {
    const co = change_orders_vnd.reduce((s, x) => s + x, 0);
    return { change_orders_vnd: co, total_vnd: base_vnd + co };
  },
  // Giả estimator C4: chênh so với phương án đầu (như /estimates/compare, không làm % chuẩn).
  estimatesCompare: async (body) => {
    const opts = (body as { options: { name: string; total_vnd: number; lines: { key: string; label: string; amount_vnd: number; detail: string | null }[] }[] }).options;
    const keys = [...new Set(opts.flatMap((o) => o.lines.map((l) => l.key)))];
    return {
      rows: keys.map((k) => {
        const a = opts.map((o) => o.lines.find((l) => l.key === k)?.amount_vnd ?? null);
        return {
          key: k, label: opts.flatMap((o) => o.lines).find((l) => l.key === k)!.label, amounts_vnd: a,
          details: opts.map((o) => o.lines.find((l) => l.key === k)?.detail ?? null),
          diffs_vnd: a.map((x) => (x === null || a[0] === null ? null : x - a[0]!)),
        };
      }),
      totals_vnd: opts.map((o) => o.total_vnd),
      total_diffs_vnd: opts.map((o) => o.total_vnd - opts[0]!.total_vnd),
      total_diff_pcts: opts.map(() => '0.0'),
      cheapest: 0,
    };
  },
  // Giả estimator: mỗi đơn vị khối lượng thêm +100.000đ, bớt −100.000đ (chỉ test luồng).
  quoteDelta: async (body) => {
    const b = body as { add_items: { quantity: string }[]; remove_items: { quantity: string }[] };
    const sum = (xs: { quantity: string }[]) => xs.reduce((s, x) => s + Number(x.quantity) * 100000, 0);
    const d = Math.round(sum(b.add_items) - sum(b.remove_items));
    return { add: null, remove: null, delta: { min: d, median: d, max: d }, warnings: [] };
  },
  // Giả estimator dựng PDF: trả '%PDF-' + JSON nhận được, để test kiểm dữ liệu gateway gửi đi.
  renderDocument: async (kind, body) => Buffer.from(`%PDF-fake ${kind} ${JSON.stringify(body)}`),
  adminPriceTables: async () => ({ items: [{ id: 'ha-noi-2026q3', region: 'ha-noi', period: '2026Q3', as_of: '2026-10-15', note: 'x', published: 9, provisional: 7 }] }),
  // Giả estimator J1: trả lại đầu vào để test kiểm gateway gửi gì.
  adminPriceImport: async (body) => {
    const b = body as { region: string; period: string; apply: boolean; documents: { title: string; pdf_b64: string }[] };
    return {
      table_id: `${b.region}-${b.period.toLowerCase()}`, applied: b.apply,
      documents: b.documents.map((d, i) => ({ id: `${b.region}-${b.period.toLowerCase()}-${i + 1}`, title: d.title, rows: 10, priced: 8, bytes: Buffer.from(d.pdf_b64, 'base64').length })),
      prices: [{ resource_id: 'tile_floor', min: 172000, median: 220000, max: 268000, kept: 3, dropped: 0 }],
      unmatched_rules: ['paint'], provisional: ['labor_35'], missing_resources: [],
    };
  },
  catalogRegions: async () => ({
    items: [
      { id: 'ha-noi', name: 'Hà Nội', period: '2026Q1', as_of: '2026-03-31', verified: false },
      { id: 'da-nang', name: 'Đà Nẵng', period: '2026Q1', as_of: '2026-03-31', verified: false },
    ],
  }),
  catalogWorkItems: async (query) => ({ region: new URLSearchParams(query).get('region'), items: [], groups: [], total: 0 }),
  catalogWorkItem: async (region, code) => ({ region, code, resources: [] }),
  catalogWorks: async (region) => ({
    region, period: '2026Q1',
    items: [
      { surface: 'floor', work: 'tile', norm_code: 'AK.51240', norm_name: 'Lát nền', unit: 'm2', materials: [{ id: 'tile_floor', unit: 'm2', price: null }] },
      { surface: 'wall', work: 'paint', norm_code: 'AK.84112', norm_name: 'Sơn tường', unit: 'm2', materials: [{ id: 'paint_interior', unit: 'lít', price: null }] },
    ],
  }),
  // Giả estimator C1: 2 nhóm (gạch lát → tile_floor, keo dán gạch chỉ để xem), 1 sản phẩm.
  materialCategories: async (region) => ({
    region, period: '2026Q3',
    items: [
      { id: 'gach-lat-nen', name: 'Gạch lát nền', unit: 'm2', resource_id: 'tile_floor', resource_name: 'Gạch lát nền', count: 1, selectable_count: 1, brands: ['NPG'], sizes: ['600x600 mm'], price: { min: 158000, max: 158000 }, group_price: { min: 180000, median: 260000, max: 450000 } },
      { id: 'keo-dan-gach', name: 'Keo dán gạch', unit: 'kg', resource_id: null, resource_name: null, count: 0, selectable_count: 0, brands: [], sizes: [], price: null, group_price: null },
    ],
  }),
  // Giả estimator C8: món có "1220x2440" là tấm rõ đơn vị, còn lại chưa rõ.
  marketAnalyze: async ({ items }) => ({
    items: items.map((x) => x.title.includes('1220x2440')
      ? { id: x.id, sold_by: 'tấm', unit_clear: true, spec: '1,22 × 2,44 m', price_per_m2: 107500, unit_prices: { 'tấm': x.price_vnd, m2: 107500 } }
      : { id: x.id, sold_by: null, unit_clear: false, spec: null, price_per_m2: null, unit_prices: {} }),
    reference_range: null,
  }),
  materials: async (query) => {
    const q = new URLSearchParams(query);
    const item = { id: 'gach-lat-nen:abc', category_id: 'gach-lat-nen', name: 'Gạch lát ceramic 60*60 cm', unit: 'm2', unit_price: 158000, selectable: true, source: { label: 'Công bố giá MẪU, tr. 1' } };
    const hit = !q.get('category') || q.get('category') === 'gach-lat-nen';
    return { total: hit ? 1 : 0, offset: Number(q.get('offset') ?? 0), items: hit ? [item] : [], echoed: query };
  },
  material: async (id) => {
    const all: Record<string, object> = {
      'gach-lat-nen:abc': { name: 'Gạch lát ceramic 60*60 cm', category_id: 'gach-lat-nen', resource_id: 'tile_floor', unit: 'm2', unit_price: 158000 },
      'gach-lat-nen:xyz': { name: 'Gạch granite 80*80 cm', category_id: 'gach-lat-nen', resource_id: 'tile_floor', unit: 'm2', unit_price: 285000 },
      'son-noi-that:k': { name: 'Sơn nội thất màu kem', category_id: 'son-noi-that', resource_id: 'paint_interior', unit: 'lít', unit_price: 120000 },
    };
    const m = all[id];
    if (!m) throw new AppError('NOT_FOUND', `Không tìm thấy vật liệu '${id}'`);
    return { id, ...m, selectable: true, source: { label: 'Công bố giá MẪU' }, group_price: { min: 180000, median: 260000, max: 450000 } };
  },
  // Giả assistant C5: không có danh sách → hỏi; có tin "gợi ý" → đề xuất 1 dòng sàn; xác nhận → hỏi tạo ảnh.
  assistantChat: async (body) => {
    const b = body as { context: { rooms: { id: string }[] }; text: string | null; event: string | null; proposal: object[]; image: { url: string } | null };
    const base = { questions: [], observations: null, dropped: [], prompt_version: 'material-advisor/test', model: 'fake:1' };
    if (b.image && !b.image.url.startsWith('fake://')) throw new Error('assistant cần URL ảnh');
    if (b.event === 'proposal_confirmed') {
      return { ...base, stage: 'offer_image', message: 'Tạo ảnh minh hoạ?', proposal: null,
        questions: [{ id: 'image', text: 'Tạo ảnh?', options: ['Có, tạo ảnh', 'Không cần'] }] };
    }
    if (b.text?.includes('gợi ý')) {
      return { ...base, stage: 'review', message: 'Đề xuất', dropped: ['WC: mã x không có trong catalog'],
        observations: b.image ? 'Ước lượng: gạch vân đá' : null,
        proposal: [...b.proposal.filter((x) => (x as { edited_by_user: boolean }).edited_by_user),
          { room_id: b.context.rooms[0]!.id, surface: 'floor', work: 'tile', resource_id: 'tile_floor', material_id: 'gach-lat-nen:abc', reason: 'Hợp phòng', alternatives: ['gach-lat-nen:xyz'] }] };
    }
    return { ...base, stage: 'gather', message: 'Cần thêm thông tin', proposal: null,
      questions: [{ id: 'budget', text: 'Phân khúc?', options: ['Tiết kiệm', 'Trung bình'] }] };
  },
  // C5 [4]: giả luồng sự kiện: vài bước + chữ rồi trả đúng kết quả assistantChat (kể cả bản test ghi đè).
  async assistantChatStream(body, onEvent) {
    onEvent({ type: 'status', key: 'read', text: 'Đang đọc yêu cầu', state: 'running' });
    onEvent({ type: 'thinking', delta: 'Cần ' });
    onEvent({ type: 'thinking', delta: 'tra gạch.' });
    onEvent({ type: 'status', key: 'read', text: 'Đang đọc yêu cầu', state: 'done' });
    onEvent({ type: 'text', delta: 'Đang ' });
    onEvent({ type: 'text', delta: 'trả lời' });
    onEvent({ type: 'pending', block: 'materials', text: 'Đang lập danh sách vật liệu…' });
    return this.assistantChat(body);
  },
  // C5 [8]: giả luồng nhập vật liệu: vài sự kiện rồi trả đúng kết quả assistantMaterialImport.
  async assistantMaterialImportStream(body, onEvent) {
    onEvent({ type: 'status', key: 'read', text: 'Đang đọc file', state: 'running' });
    onEvent({ type: 'pending', block: 'import_table', text: 'Đang dựng bảng vật liệu…' });
    onEvent({ type: 'status', key: 'read', text: 'Đang đọc file', state: 'done' });
    return this.assistantMaterialImport(body);
  },
  assistantInspect: async () => ({ is_room: true, room_kind: 'Phòng ngủ', furniture: ['ghế đỏ', 'rèm'], visible_surfaces: ['floor', 'wall'] }),
  assistantEditRequest: async () => ({ scope: 'out', changes: [], summary_vi: 'Mình chỉ hỗ trợ chỉnh ảnh phòng này.' }),
  assistantImage: async () => ({ image_b64: Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 7]).toString('base64'), mime: 'image/png', generator: 'placeholder', placeholder: true, caption: 'Ảnh minh hoạ tạm' }),
  geometryAreas: async (body) => {
    // Như estimator /geometry/areas nhưng làm tròn bằng toFixed: chỉ để test luồng gateway.
    const r = (body as { rooms: { room: string; length_m: string; width_m: string; height_m: string; openings: { width_m: string; height_m: string; count: number }[] }[] }).rooms[0]!;
    const [l, w, h] = [r.length_m, r.width_m, r.height_m].map(Number) as [number, number, number];
    const o = r.openings.reduce((s, x) => s + Number(x.width_m) * Number(x.height_m) * x.count, 0);
    const f = (x: number) => x.toFixed(2);
    return { rooms: [{ room: r.room, floor_m2: f(l * w), ceiling_m2: f(l * w), perimeter_m: f(2 * (l + w)), wall_gross_m2: f(2 * (l + w) * h), openings_m2: f(o), wall_net_m2: f(2 * (l + w) * h - o) }] };
  },
  // Giả vision C3: 3 mẫu như data/textures (đủ để test kiểm bề mặt).
  textures: async () => ({
    items: [
      { id: 'G03', name: 'Gạch vân gỗ sồi 15x80', surfaces: ['floor'], category_id: 'gach-lat-nen', tile_cm: [15, 80], cover_cm: 160, image: 'images/G03.png' },
      { id: 'P02', name: 'Sơn xanh sage', surfaces: ['wall'], category_id: 'son-noi-that', tile_cm: null, cover_cm: 100, image: 'images/P02.png' },
      { id: 'T01', name: 'Trần thạch cao', surfaces: ['ceiling'], cover_cm: 100, image: 'images/T01.png' },
    ],
  }),
  textureImage: async (id) => {
    if (!['G03', 'P02', 'T01'].includes(id)) throw new AppError('NOT_FOUND', `Không tìm thấy /textures/${id}/image`);
    return { data: Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, ...Buffer.from(id)]), contentType: 'image/png' };
  },
  // Giả vision B6: không có model → test nào cần thì tự ghi đè.
  wallCondition: async () => {
    throw new Error('vision B6 chưa giả lập trong test này');
  },
  retexture: async (body) => {
    const b = body as { photo: string; surfaces: Record<string, string> };
    if (!b.photo.startsWith('fake://')) throw new Error('vision cần URL ảnh');
    if (b.photo.includes(createHash('sha256').update(fakeJpeg('hong')).digest('hex'))) {
      throw new Error('Không tìm thấy bề mặt đã chọn trong ảnh');
    }
    const src = b.photo.split('?')[0]!;
    const jpeg = (s: string) => fakeJpeg(s).toString('base64');
    return {
      before_jpeg_b64: jpeg(`truoc ${src}`),
      after_jpeg_b64: jpeg(`sau ${src} ${JSON.stringify(b.surfaces)}`),
      width: 1024, height: 768,
      applied: Object.entries(b.surfaces).map(([surface, texture_id]) => ({ surface, texture_id, coverage_pct: 30.5 })),
      mode: 'moge',
      notes: ['xem trước'],
    };
  },
  measure: async (body) => {
    const photos = (body as { photos: string[] }).photos;
    // Gateway gửi URL ký của ảnh gốc (FakeStorage: fake://...).
    if (!photos.every((u) => u.startsWith('fake://'))) throw new Error('vision cần URL ảnh');
    // Ảnh "hỏng": publicId = sha256 nội dung (FakeStorage).
    if (photos[0]!.includes(createHash('sha256').update(fakeJpeg('hong')).digest('hex'))) {
      throw new Error('Ảnh 1: Không thấy đủ mặt sàn');
    }
    return { length_m: 2.73, width_m: 2.436, height_m: 2.296, error_pct: 2, mode: 'moge', scale_how: 'biết dai = 2.73 m', notes: ['n1'] };
  },
};

/**
 * pnpm test       → store RAM.
 * pnpm test:pg    → cùng bộ test trên Postgres (DATABASE_URL trong .env), mỗi app 1 schema tạm, xoá khi xong.
 */
const PG = process.env.TEST_STORE === 'postgres';
const pgStores: { store: PgStore; schema: string }[] = [];
if (PG) {
  if (existsSync('.env')) process.loadEnvFile('.env');
  afterAll(async () => {
    for (const { store, schema } of pgStores.splice(0)) {
      await dropSchema(store.db, schema);
      await store.close();
    }
    // File nhiều ca (vd. material-import-files: 17 schema) dọn lâu hơn 10 s mặc định trên máy chậm.
  }, 120_000);
}

/** Store cho test: Postgres (schema tạm) khi TEST_STORE=postgres, còn lại RAM. */
export async function testStore(): Promise<Store> {
  if (!PG) return createMemoryStore();
  const url = process.env.TEST_DATABASE_URL || process.env.DATABASE_URL;
  if (!url) throw new Error('TEST_STORE=postgres cần DATABASE_URL');
  const schema = `t_${randomUUID().replace(/-/g, '').slice(0, 12)}`;
  const store = await createPgStore(url, schema);
  pgStores.push({ store, schema });
  return store;
}

export async function testApp(
  opts: { store?: Store; python?: Partial<PythonServices>; env?: Record<string, string>; shops?: ShopSearchProvider | null; market?: MarketPriceProvider | null } = {},
) {
  return buildApp({
    config: loadConfig(opts.env ?? {}),
    verifier: fakeVerifier,
    python: { ...fakePython, ...opts.python },
    geo: fakeGeo,
    // Không gọi Serper thật trong test: mặc định "chưa cấu hình", test C7 truyền bản giả.
    shops: opts.shops ?? null,
    market: opts.market ?? null,
    store: opts.store ?? (await testStore()),
  });
}

export const THO = { 'x-dev-user': 'tho1:contractor' };
export const KHACH = { 'x-dev-user': 'kh1:client:0901234567:an@example.com' };
export const NGUOI_LA = { 'x-dev-user': 'kh2:client:0987654321' };

type App = Awaited<ReturnType<typeof testApp>>;

/** Thợ tạo khách + dự án 1 phòng, khách chấp nhận lời mời. */
export async function setupProject(app: App, { accept = true }: { accept?: boolean } = {}) {
  const client = await app.inject({
    method: 'POST', url: '/v1/clients', headers: THO, payload: { name: 'Anh An', phone: '0901234567' },
  });
  const created = (
    await app.inject({
      method: 'POST', url: '/v1/projects', headers: THO,
      payload: { clientId: client.json().id, name: 'Nhà anh An', address: 'Cầu Giấy', rooms: [{ name: 'Phòng ngủ' }] },
    })
  ).json();
  if (accept) await app.inject({ method: 'POST', url: `/v1/invites/${created.invite.id}/accept`, headers: KHACH });
  return { project: created.project as { id: string; rooms: { id: string; name: string }[] }, client: client.json() as { id: string } };
}

/** Chờ job xem trước (C3) xong. */
export async function waitPreview(app: App, id: string, headers: Record<string, string> = THO) {
  for (let i = 0; i < 50; i++) {
    const v = (await app.inject({ url: `/v1/previews/${id}`, headers })).json();
    if (v.status !== 'processing') return v;
    await new Promise((r) => setTimeout(r, 5));
  }
  throw new Error('job xem trước chưa xong');
}

/** Chờ job nền (đo ảnh) xong: hỏi lại tới khi hết 'processing'. */
export async function waitMeasurement(app: App, id: string) {
  for (let i = 0; i < 50; i++) {
    const m = (await app.inject({ url: `/v1/measurements/${id}`, headers: THO })).json();
    if (m.status !== 'processing') return m;
    await new Promise((r) => setTimeout(r, 5));
  }
  throw new Error('job đo chưa xong');
}

/** F1 [3]: dự án có 1 phòng và dự toán, cho phép thử khi khách chưa liên kết. */
export async function setupEstimate(app: App, options?: { accept?: boolean }) {
  const { project } = await setupProject(app, options);
  const roomId = project.rooms[0]!.id;
  const m = await app.inject({
    method: 'POST', url: `/v1/projects/${project.id}/rooms/${roomId}/measurements`, headers: THO,
    payload: { lengthM: '4', widthM: '3', heightM: '2.5' },
  });
  await app.inject({ method: 'POST', url: `/v1/measurements/${m.json().id}/confirm`, headers: THO, payload: {} });
  const e = await app.inject({
    method: 'POST', url: `/v1/projects/${project.id}/estimates`, headers: THO,
    payload: { items: [{ roomId, surface: 'floor', work: 'tile' }] },
  });
  return { project, roomId, estimate: e.json() as { id: string } };
}

export const post = (app: App, url: string, headers: Record<string, string>, payload: object = {}) =>
  app.inject({ method: 'POST', url, headers, payload });

/** Dự án đã ký: 2 hạng mục (sàn lát gạch + trần sơn, mỗi dòng 12 m² → giả 1.200.000đ), khách duyệt báo giá. */
export async function setupContract(app: App) {
  const { project } = await setupProject(app);
  const roomId = project.rooms[0]!.id;
  const m = await post(app, `/v1/projects/${project.id}/rooms/${roomId}/measurements`, THO, { lengthM: '4', widthM: '3', heightM: '2.5' });
  await post(app, `/v1/measurements/${m.json().id}/confirm`, THO);
  const e = await post(app, `/v1/projects/${project.id}/estimates`, THO, {
    items: [{ roomId, surface: 'floor', work: 'tile' }, { roomId, surface: 'ceiling', work: 'paint' }],
  });
  const q = await post(app, `/v1/projects/${project.id}/quotes`, THO, { estimateId: e.json().id });
  await post(app, `/v1/quotes/${q.json().id}/send`, THO);
  await post(app, `/v1/quotes/${q.json().id}/approve`, KHACH);
  return { project, roomId, quote: q.json() as { id: string } };
}

/** Body multipart/form-data cho app.inject (ảnh giả là bytes JPEG). */
export function multipart(fields: Record<string, string>, files: Buffer[]) {
  const boundary = `----handoff${randomUUID()}`;
  const parts: Buffer[] = [];
  for (const [k, v] of Object.entries(fields)) {
    parts.push(Buffer.from(`--${boundary}\r\nContent-Disposition: form-data; name="${k}"\r\n\r\n${v}\r\n`));
  }
  files.forEach((f, i) => {
    parts.push(Buffer.from(`--${boundary}\r\nContent-Disposition: form-data; name="file"; filename="anh${i}.jpg"\r\nContent-Type: image/jpeg\r\n\r\n`));
    parts.push(f, Buffer.from('\r\n'));
  });
  parts.push(Buffer.from(`--${boundary}--\r\n`));
  return { payload: Buffer.concat(parts), headers: { 'content-type': `multipart/form-data; boundary=${boundary}` } };
}

/** "Ảnh" JPEG giả: chỉ cần header đúng để nhận dạng định dạng; nội dung khác nhau → sha khác. */
export const fakeJpeg = (tag: string) => Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.from(tag)]);

/** Thợ tải 2 ảnh đo của phòng, trả photoIds. */
export async function uploadMeasurePhotos(app: App, projectId: string, roomId: string, tags = ['a', 'b']) {
  const m = multipart({ kind: 'measure', roomId }, tags.map(fakeJpeg));
  const r = await app.inject({ method: 'POST', url: `/v1/projects/${projectId}/photos`, headers: { ...THO, ...m.headers }, payload: m.payload });
  return (r.json().items as { id: string }[]).map((x) => x.id);
}

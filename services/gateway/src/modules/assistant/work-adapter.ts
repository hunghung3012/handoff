import type { PythonServices } from '../../clients/python.js';
import type { ProposalItem, Surface } from '../../store/types.js';

type Key = { surface: Surface; work: string };
type Resource = { id: string; category_id?: string | null; kind?: string };
type Legacy = Key & { norm_code: string; norm_name: string; label?: string; materials: Resource[] };
type Common = { code: string; label: string; surfaces: Key[]; common_rank: number };
type Mapping = { id: string; representative: string; categoryId?: string };

/** C2 [2.4]: chỉ truyền mã đại diện cho assistant. Thứ tự hao phí quyết định mã thật đầu tiên. */
export async function workAdapter(python: PythonServices, region: string) {
  const [legacy, common, categories] = await Promise.all([
    python.catalogWorks(region) as Promise<{ items: Legacy[] }>,
    python.catalogWorkItems(new URLSearchParams({ region, common: 'true', limit: '60' }).toString()) as Promise<{ items: Common[] }>,
    python.materialCategories(region) as Promise<{ items: { id: string; resource_id?: string }[] }>,
  ]);
  const candidates = new Map<string, Key & { code: string; name: string; legacy?: Resource[] }>();
  const key = (w: Key) => w.surface + ':' + w.work;
  for (const w of legacy.items) {
    candidates.set(key(w), { surface: w.surface, work: w.work, code: w.norm_code, name: w.label ?? w.norm_name, legacy: w.materials });
  }
  for (const w of [...common.items].sort((a, b) => a.common_rank - b.common_rank)) {
    for (const s of w.surfaces) {
      if (['floor', 'wall', 'ceiling'].includes(s.surface) && !candidates.has(key(s))) {
        candidates.set(key(s), { ...s, code: w.code, name: w.label });
      }
    }
  }
  const details = new Map<string, Resource[]>();
  await Promise.all([...new Set([...candidates.values()].map((w) => w.code))].map(async (code) => {
    const item = await python.catalogWorkItem(region, code) as { resources: Resource[] };
    details.set(code, item.resources);
  }));
  const works = [];
  const mappings = new Map<string, Mapping[]>();
  for (const w of candidates.values()) {
    const material = details.get(w.code)!.filter((r) => r.kind === 'material' || (!r.kind && r.category_id));
    const rows: Mapping[] = [];
    for (const r of material.length ? material : w.legacy ?? []) {
      const category = categories.items.find((c) => r.category_id ? c.id === r.category_id : c.resource_id === r.id);
      // /works cũ có thể chỉ có materials. Chi tiết TT38 chỉ chọn được khi có nhóm.
      if (!category?.resource_id && (material.length || !w.legacy)) continue;
      rows.push({ id: r.id, representative: category?.resource_id ?? r.id, categoryId: category?.id });
    }
    if (!w.legacy && !rows.length) continue;
    mappings.set(key(w), rows);
    works.push({ surface: w.surface, work: w.work, name: w.name, resources: [...new Set(rows.map((r) => r.representative))] });
    if (works.length === 60) break;
  }
  function resolve(i: Key & { resourceId: string }, fromAI = false) {
    const rows = mappings.get(key(i)) ?? [];
    return (!fromAI && rows.find((r) => r.id === i.resourceId)) ||
      rows.find((r) => r.representative === i.resourceId);
  }
  function actual(i: ProposalItem, fromAI = false): ProposalItem {
    const mapping = resolve(i, fromAI);
    return mapping ? { ...i, resourceId: mapping.id, categoryId: mapping.categoryId } : i;
  }
  function forAI(i: ProposalItem): ProposalItem {
    return { ...i, resourceId: resolve(i)?.representative ?? i.resourceId };
  }
  // Chỉ gửi một dòng cho mỗi mã đại diện. Các dòng phụ vẫn thuộc proposal của thợ.
  function proposalForAI(items: ProposalItem[]) {
    const selected = new Map<string, ProposalItem>();
    for (const item of items) {
      const representative = forAI(item);
      const k = JSON.stringify([item.roomId, key(item), representative.resourceId]);
      if (!selected.has(k) || actual(representative, true).resourceId === item.resourceId) {
        selected.set(k, representative);
      }
    }
    return [...selected.values()];
  }
  function fromProposal(items: ProposalItem[], previous: ProposalItem[]) {
    const result = items.map((i) => actual(i, true));
    for (const old of previous) {
      const line = actual(old);
      if (actual(forAI(line), true).resourceId === line.resourceId) continue;
      if (!result.some((x) => x.roomId === line.roomId && key(x) === key(line) && x.resourceId === line.resourceId)) {
        result.push(line);
      }
    }
    return result;
  }
  return { works, resolve, actual, forAI, proposalForAI, fromProposal };
}

export type WorkAdapter = Awaited<ReturnType<typeof workAdapter>>;

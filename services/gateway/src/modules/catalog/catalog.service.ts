import type { Deps } from '../../deps.js';
import { camelize } from '../../shared/case.js';
import { AppError } from '../../shared/errors.js';
import { fold } from '../../shared/text.js';
import type { ContractorMaterial, MaterialPriceSource } from '../../store/types.js';
import type { ContractorMaterialBody, MaterialQuery } from './catalog.schema.js';

/** Nhãn nguồn giá hiện trên thẻ vật liệu (biết giá nào cần soát lại). */
export const PRICE_LABEL: Record<MaterialPriceSource, string> = {
  manual: 'Giá thợ nhập',
  document: 'Giá từ file báo giá',
  user: 'Giá thợ báo khi nhập qua AI',
  catalog: 'Giá tham khảo Sở XD',
};

export interface MaterialCategory {
  id: string;
  name: string;
  unit: string;
  resourceId: string | null;
  resourceName: string | null;
  count: number;
  selectableCount: number;
  brands: string[];
  sizes: string[];
  price: { min: number; max: number } | null;
  groupPrice: { min: number; median: number; max: number } | null;
}

/**
 * C1: danh mục vật liệu. Sản phẩm công bố giá do estimator giữ (catalog.materials); vật liệu thợ tự nhập ở gateway.
 * Gateway không tính tiền: giá thợ nhập chỉ được lưu và chuyển cho estimator khi lập dự toán.
 */
export function catalogService({ store, python, files }: Deps) {
  async function categories(region = 'ha-noi') {
    return camelize<{ region: string; period: string | null; items: MaterialCategory[] }>(
      await python.materialCategories(region),
    );
  }

  async function category(id: string) {
    const c = (await categories()).items.find((x) => x.id === id);
    if (!c) throw new AppError('VALIDATION_ERROR', `Không có nhóm vật liệu '${id}'`);
    return c;
  }

  function view(m: ContractorMaterial, cats: MaterialCategory[]) {
    const c = cats.find((x) => x.id === m.categoryId);
    const { source: origin, ...rest } = m;
    return {
      ...rest,
      category: c?.name ?? m.categoryId,
      resourceId: c?.resourceId ?? null,
      selectable: Boolean(c?.resourceId),
      // `source` giữ dạng cũ { label } cho màn chọn vật liệu; cách nhập (tay / mẫu / AI) ở `importedVia`.
      source: { label: PRICE_LABEL[m.priceSource ?? 'manual'] },
      importedVia: origin ?? 'manual',
      priceSource: m.priceSource ?? 'manual',
      custom: true,
      ...(m.photo ? { photoUrl: files.thumbnailUrl(m.photo).url } : {}),
    };
  }

  async function own(uid: string, id: string) {
    const m = await store.contractorMaterials.get(id);
    if (!m || m.contractorId !== uid) throw new AppError('NOT_FOUND', 'Không tìm thấy vật liệu');
    return m;
  }

  return {
    categories,

    /** Sản phẩm công bố (phân trang ở estimator) + vật liệu của thợ khớp cùng bộ lọc (luôn trả hết, thường ít). */
    async search(uid: string, f: MaterialQuery) {
      const params = new URLSearchParams();
      for (const [k, v] of Object.entries({
        region: f.region, category: f.category, q: f.q, brand: f.brand, size: f.size, min: f.min, max: f.max,
        resource_id: f.resourceId, selectable: f.selectable,
        offset: (f.page - 1) * f.pageSize, limit: f.pageSize,
      })) {
        if (v !== undefined && v !== '') params.set(k, String(v));
      }
      const [published, cats, mine] = await Promise.all([
        python.materials(params.toString()),
        categories(f.region),
        store.contractorMaterials.listByContractor(uid),
      ]);
      const words = fold(f.q).split(' ').filter(Boolean);
      const allowed = f.resourceId ? new Set(cats.items.filter((c) => c.resourceId === f.resourceId).map((c) => c.id)) : undefined;
      const mineHit = mine.filter((m) => {
        const text = fold([m.name, m.brand, m.spec].filter(Boolean).join(' '));
        return (
          (!f.category || m.categoryId === f.category) &&
          (!allowed || allowed.has(m.categoryId)) &&
          (!f.brand || fold(m.brand) === fold(f.brand)) &&
          (f.min === undefined || m.unitPriceVnd >= f.min) &&
          (f.max === undefined || m.unitPriceVnd <= f.max) &&
          words.every((w) => text.includes(w))
        );
      });
      const p = camelize<{ total: number; items: unknown[] }>(published);
      return {
        page: f.page,
        pageSize: f.pageSize,
        total: p.total,
        items: p.items,
        mine: mineHit.map((m) => view(m, cats.items)),
      };
    },

    async detail(id: string, region = 'ha-noi') {
      return camelize(await python.material(id, region));
    },

    async listMine(uid: string) {
      const cats = (await categories()).items;
      return (await store.contractorMaterials.listByContractor(uid)).map((m) => view(m, cats));
    },

    async create(uid: string, b: ContractorMaterialBody) {
      const c = await category(b.categoryId);
      const m = await store.contractorMaterials.create({ ...b, contractorId: uid, unit: c.unit, priceSource: 'manual', source: 'manual' });
      return view(m, [c]);
    },

    async update(uid: string, id: string, b: Partial<ContractorMaterialBody>) {
      const cur = await own(uid, id);
      const c = await category(b.categoryId ?? cur.categoryId);
      // Thợ sửa giá tay → nguồn giá thành 'manual' (bỏ mã tham khảo Sở XD nếu có).
      const price = b.unitPriceVnd !== undefined && b.unitPriceVnd !== cur.unitPriceVnd
        ? { priceSource: 'manual' as const, priceRef: null as unknown as undefined }
        : {};
      const m = await store.contractorMaterials.update(id, { ...b, ...price, unit: c.unit, updatedAt: new Date().toISOString() });
      return view(m, [c]);
    },

    async remove(uid: string, id: string) {
      const cur = await own(uid, id);
      if (cur.photo) await files.delete(cur.photo.publicId);
      await store.contractorMaterials.remove(id);
    },

    async setPhoto(uid: string, id: string, data: Buffer) {
      const cur = await own(uid, id);
      const f = await files.upload(data, { folder: `handoff/contractors/${uid}/materials`, publicId: `material-${id}` });
      if (!['png', 'jpg', 'jpeg', 'webp', 'heic'].includes(f.format.toLowerCase())) {
        await files.delete(f.publicId);
        throw new AppError('VALIDATION_ERROR', `Ảnh phải là PNG/JPG/WebP/HEIC (nhận '${f.format}')`);
      }
      if (cur.photo && cur.photo.publicId !== f.publicId) await files.delete(cur.photo.publicId);
      const c = await category(cur.categoryId);
      return view(await store.contractorMaterials.update(id, { photo: { publicId: f.publicId, version: f.version, format: f.format } }), [c]);
    },

    /** Lựa chọn vật liệu của 1 hạng mục → payload estimator (vật liệu thợ nhập lấy giá từ DB, không từ app). */
    /** C5: vật liệu (catalog hoặc thợ tự nhập) → dạng hiển thị như màn chọn vật liệu, kèm resourceId. null nếu không có. */
    async refView(uid: string, ref: { materialId?: string; contractorMaterialId?: string }, region = 'ha-noi') {
      try {
        if (ref.materialId) return camelize<Record<string, unknown>>(await python.material(ref.materialId, region));
        if (ref.contractorMaterialId) return view(await own(uid, ref.contractorMaterialId), (await categories()).items);
      } catch (e) {
        if (e instanceof AppError && e.code === 'NOT_FOUND') return null;
        throw e;
      }
      return null;
    },

    async toEstimatorChoices(uid: string, materials: Record<string, { materialId: string } | { contractorMaterialId: string }>) {
      const out: Record<string, unknown> = {};
      for (const [rid, ref] of Object.entries(materials)) {
        if ('materialId' in ref) {
          out[rid] = { material_id: ref.materialId };
          continue;
        }
        const m = await own(uid, ref.contractorMaterialId);
        out[rid] = {
          custom: {
            id: m.id, name: m.name, brand: m.brand ?? null, spec: m.spec ?? null, category_id: m.categoryId,
            unit: m.unit, unit_price: String(m.unitPriceVnd), note: m.note ?? null,
          },
        };
      }
      return out;
    },
  };
}

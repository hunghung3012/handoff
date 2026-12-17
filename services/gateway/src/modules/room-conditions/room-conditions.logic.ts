import type { RoomCondition, RoomConditionPhoto, RoomConditionPhotoStatus } from '../../store/types.js';

/**
 * B6: phần thuần của tình trạng phòng (gộp lỗi, % tiến độ). Không đụng store / mạng để test thẳng.
 * docs/01-requirements/features/b6-room-condition.md
 */

/** Đang processing quá lâu (gateway khởi động lại giữa chừng): coi như lỗi để thợ thử lại. */
export const STALE_MS = 15 * 60_000;
export const STALE_ERROR = 'Phân tích bị gián đoạn, bấm thử lại';

/** Các loại lỗi model biết (trừ Normal). Tick lưu theo loại lỗi. */
export const DEFECT_LABELS = ['Algae', 'Dampness', 'Major_Crack', 'Minor_Crack', 'Peeling', 'Spalling', 'Stain'] as const;

export function effectiveStatus(p: RoomConditionPhoto, now = Date.now()): { status: RoomConditionPhotoStatus; error?: string } {
  if (p.status === 'processing' && now - Date.parse(p.startedAt ?? p.createdAt) > STALE_MS) {
    return { status: 'failed', error: STALE_ERROR };
  }
  return { status: p.status, ...(p.error ? { error: p.error } : {}) };
}

export interface FindingSummary {
  label: string;
  labelVi: string;
  checked: boolean;
  /** Số ảnh thấy lỗi này. */
  photoCount: number;
  /** Số vùng khoanh được (ô lưới; lỗi chỉ thấy ở cả ảnh tính 1 vùng). */
  regionCount: number;
  maxConfidence: number;
  /** Id bản ghi ảnh (RoomConditionPhoto) có lỗi này, theo thứ tự thêm. */
  photoIds: string[];
}

export interface ConditionProgress {
  batchTotal: number;
  batchDone: number;
  batchFailed: number;
  /** 0–100, ảnh xong (kể cả lỗi) / tổng ảnh của lượt mới nhất. */
  percent: number;
  running: boolean;
}

/** Ảnh còn dùng (chưa bỏ), cũ trước. */
export const activePhotos = (photos: RoomConditionPhoto[]) =>
  photos.filter((p) => !p.removedAt).sort((a, b) => a.createdAt.localeCompare(b.createdAt));

export function progressOf(photos: RoomConditionPhoto[], now = Date.now()): ConditionProgress {
  const act = activePhotos(photos);
  const last = act.at(-1);
  if (!last) return { batchTotal: 0, batchDone: 0, batchFailed: 0, percent: 0, running: false };
  const batch = act.filter((p) => p.batchId === last.batchId).map((p) => effectiveStatus(p, now).status);
  const done = batch.filter((s) => s === 'done').length;
  const failed = batch.filter((s) => s === 'failed').length;
  return {
    batchTotal: batch.length,
    batchDone: done,
    batchFailed: failed,
    percent: Math.round(((done + failed) / batch.length) * 100),
    running: batch.some((s) => s === 'processing'),
  };
}

/** Gộp lỗi của các ảnh đã xong theo loại lỗi; xếp theo % cao nhất giảm dần. */
export function aggregateFindings(cond: Pick<RoomCondition, 'uncheckedLabels'> | undefined, photos: RoomConditionPhoto[]): FindingSummary[] {
  const unchecked = new Set(cond?.uncheckedLabels ?? []);
  const by = new Map<string, FindingSummary>();
  for (const p of activePhotos(photos)) {
    if (p.status !== 'done' || !p.result) continue;
    for (const f of p.result.findings) {
      const s =
        by.get(f.label) ??
        by
          .set(f.label, {
            label: f.label,
            labelVi: f.labelVi,
            checked: !unchecked.has(f.label),
            photoCount: 0,
            regionCount: 0,
            maxConfidence: 0,
            photoIds: [],
          })
          .get(f.label)!;
      s.photoCount += 1;
      s.regionCount += f.tiles.length || 1;
      s.maxConfidence = Math.max(s.maxConfidence, f.maxConfidence);
      s.photoIds.push(p.id);
    }
  }
  return [...by.values()].sort((a, b) => b.maxConfidence - a.maxConfidence || a.label.localeCompare(b.label));
}

/** Bối cảnh cho AI dự toán: chỉ tình trạng đã xác nhận, chỉ lỗi còn tick (AGENTS.md luật 5). */
export function conditionForAI(cond: RoomCondition | undefined, photos: RoomConditionPhoto[]) {
  if (!cond?.confirmedAt) return undefined;
  const findings = aggregateFindings(cond, photos).filter((f) => f.checked);
  return {
    confirmed_at: cond.confirmedAt,
    photos: activePhotos(photos).filter((p) => p.status === 'done').length,
    defects: findings.map((f) => ({
      label: f.label,
      name: f.labelVi,
      photos: f.photoCount,
      regions: f.regionCount,
      max_confidence: Math.round(f.maxConfidence * 100) / 100,
    })),
  };
}

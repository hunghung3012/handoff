import { z } from 'zod';
import type { Deps } from '../../deps.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { sniffFormat } from '../../storage/file-storage.js';

/** Ảnh chụp điện thoại vài MB; giới hạn chặt hơn ảnh dự án vì ảnh đi thẳng sang vision dạng base64. */
export const MAX_PHOTO_BYTES = 15 * 1024 * 1024;
const MIME: Record<string, string> = { jpg: 'image/jpeg', png: 'image/png', heic: 'image/heic' };

export const AssessFields = z.object({
  grid: z.coerce.number().int().min(1).max(4).default(3),
});

/** Kết quả vision (snake_case) → API gateway (camelCase). */
const VisionProb = z.object({ label: z.string(), label_vi: z.string(), p: z.number() });
const VisionResult = z.object({
  mode: z.string(),
  model: z.string().nullable().optional(),
  width: z.number(),
  height: z.number(),
  grid: z.number(),
  overall: z.array(VisionProb),
  overall_uncertain: z.boolean(),
  tiles: z.array(
    z.object({
      row: z.number(),
      col: z.number(),
      box: z.array(z.number()),
      label: z.string(),
      label_vi: z.string(),
      confidence: z.number(),
      uncertain: z.boolean(),
    }),
  ),
  findings: z.array(
    z.object({
      label: z.string(),
      label_vi: z.string(),
      max_confidence: z.number(),
      whole_image: z.boolean(),
      tiles: z.array(z.array(z.number())),
    }),
  ),
  notes: z.array(z.string()),
});

export function wallConditionService(deps: Deps) {
  return {
    /**
     * B6 (thử nghiệm): gợi ý tình trạng tường từ 1 ảnh. Không lưu gì: chưa gắn dự án, chưa có bước thợ xác nhận.
     * Khi tích hợp vào dự án thì kết quả phải qua bước thợ xác nhận (AGENTS.md luật 5).
     */
    async assess(_user: AuthUser, data: Buffer, grid: number) {
      const format = sniffFormat(data);
      const mime = MIME[format];
      if (!mime) throw new AppError('VALIDATION_ERROR', 'Ảnh phải là JPG, PNG hoặc HEIC');
      const raw = await deps.python.wallCondition({ photo: `data:${mime};base64,${data.toString('base64')}`, grid });
      const r = VisionResult.parse(raw);
      return {
        mode: r.mode,
        model: r.model ?? null,
        width: r.width,
        height: r.height,
        grid: r.grid,
        overall: r.overall.map((o) => ({ label: o.label, labelVi: o.label_vi, p: o.p })),
        overallUncertain: r.overall_uncertain,
        tiles: r.tiles.map((t) => ({
          row: t.row,
          col: t.col,
          box: t.box,
          label: t.label,
          labelVi: t.label_vi,
          confidence: t.confidence,
          uncertain: t.uncertain,
        })),
        findings: r.findings.map((f) => ({
          label: f.label,
          labelVi: f.label_vi,
          maxConfidence: f.max_confidence,
          wholeImage: f.whole_image,
          tiles: f.tiles,
        })),
        notes: r.notes,
      };
    },
  };
}

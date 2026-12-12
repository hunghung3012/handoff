import { z } from 'zod';
import { ROOM_KINDS } from '../../store/types.js';

/** Kích thước: nhận số hoặc chuỗi, lưu chuỗi decimal (không float). */
export const Meters = z
  .union([z.string(), z.number()])
  .transform((v) => String(v).trim().replace(',', '.'))
  .refine((s) => /^\d+(\.\d+)?$/.test(s) && Number(s) > 0 && Number(s) < 100, 'Phải là số mét > 0');

export const OpeningBody = z.object({
  name: z.string().trim().min(1).max(60).default('cửa'),
  widthM: Meters,
  heightM: Meters,
  count: z.number().int().min(1).max(50).default(1),
});

export const RoomBody = z.object({
  name: z.string().trim().min(1).max(80),
  kind: z.enum(ROOM_KINDS).default('other'),
});

/** Sửa khu vực: đổi tên và/hoặc loại. */
export const RoomPatchBody = z
  .object({ name: z.string().trim().min(1).max(80).optional(), kind: z.enum(ROOM_KINDS).optional() })
  .refine((b) => b.name !== undefined || b.kind !== undefined, 'Cần name hoặc kind');

export const ManualMeasurementBody = z.object({
  lengthM: Meters,
  widthM: Meters,
  heightM: Meters,
  openings: z.array(OpeningBody).max(30).default([]),
});

/** 2 ảnh VUÔNG GÓC đã tải lên (POST /v1/projects/:id/photos, kind=measure) + thang đo. */
export const PhotoMeasurementBody = z.object({
  photoIds: z.array(z.string().min(1)).length(2),
  scale: z
    .object({
      markerMm: z.number().positive().optional(),
      knownLengthM: z.number().positive().optional(),
      knownSide: z.enum(['dai', 'rong', 'cao']).default('dai'),
    })
    .refine((s) => s.markerMm || s.knownLengthM, 'Cần markerMm hoặc knownLengthM (thang đo)'),
});

/** B4: thợ xác nhận, có thể sửa số AI trước khi xác nhận. Cửa (B5) nhập ở bước này. */
export const ConfirmMeasurementBody = z.object({
  lengthM: Meters.optional(),
  widthM: Meters.optional(),
  heightM: Meters.optional(),
  openings: z.array(OpeningBody).max(30).optional(),
});

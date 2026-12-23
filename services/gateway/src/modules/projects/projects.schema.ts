import { z } from 'zod';
import { PlaceInput } from '../../geo/place.js';
import { RoomBody } from '../rooms/rooms.schema.js';

export const UpdateProjectBody = z
  .object({
    name: z.string().trim().min(1).max(160).optional(),
    address: z.string().trim().min(1).max(300).optional(),
    location: PlaceInput.optional(),
    region: z.string().trim().min(1).max(40).optional(),
    regionSource: z.literal('address').optional(),
  }).refine((b) => !(b.region && b.regionSource), 'Chỉ chọn một trong vùng giá thủ công và theo địa chỉ');

export const CreateProjectBody = z.object({
  clientId: z.string().min(1),
  name: z.string().trim().min(1).max(160),
  address: z.string().trim().min(1).max(300),
  location: PlaceInput.optional(),
  /** B1 [2.2]: có vùng tường minh thì thợ chọn thủ công. */
  region: z.string().trim().min(1).max(40).optional(),
  rooms: z.array(RoomBody).default([]),
});

export type CreateProjectBody = z.infer<typeof CreateProjectBody>;

export type UpdateProjectBody = z.infer<typeof UpdateProjectBody>;

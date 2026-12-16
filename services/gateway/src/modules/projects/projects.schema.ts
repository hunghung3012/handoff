import { z } from 'zod';
import { PlaceInput } from '../../geo/place.js';
import { RoomBody } from '../rooms/rooms.schema.js';

export const UpdateProjectBody = z
  .object({
    name: z.string().trim().min(1).max(160).optional(),
    address: z.string().trim().min(1).max(300).optional(),
    location: PlaceInput.optional(),
  });

export const CreateProjectBody = z.object({
  clientId: z.string().min(1),
  name: z.string().trim().min(1).max(160),
  address: z.string().trim().min(1).max(300),
  location: PlaceInput.optional(),
  /** Bỏ trống → khu vực giá trong hồ sơ thợ, không có thì 'ha-noi'. */
  region: z.string().trim().min(1).max(40).optional(),
  rooms: z.array(RoomBody).default([]),
});

export type CreateProjectBody = z.infer<typeof CreateProjectBody>;

export type UpdateProjectBody = z.infer<typeof UpdateProjectBody>;

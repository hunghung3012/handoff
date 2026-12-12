import { z } from 'zod';
import { RoomBody } from '../rooms/rooms.schema.js';

/** Toạ độ dự án: có thì phải đủ lat + lng (Việt Nam ~ 8–24°B, 102–110°Đ; không chặn ngoài VN). */
export const Location = z.object({
  lat: z.number().min(-90).max(90).optional(),
  lng: z.number().min(-180).max(180).optional(),
  placeSource: z.enum(['map', 'gps', 'search']).optional(),
});

export const UpdateProjectBody = z
  .object({
    name: z.string().trim().min(1).max(160).optional(),
    address: z.string().trim().min(1).max(300).optional(),
    ...Location.shape,
  })
  .refine((b) => (b.lat === undefined) === (b.lng === undefined), 'lat và lng đi cùng nhau');

export const CreateProjectBody = z.object({
  clientId: z.string().min(1),
  name: z.string().trim().min(1).max(160),
  address: z.string().trim().min(1).max(300),
  ...Location.shape,
  region: z.string().default('ha-noi'),
  rooms: z.array(RoomBody).default([]),
}).refine((b) => (b.lat === undefined) === (b.lng === undefined), 'lat và lng đi cùng nhau');

export type CreateProjectBody = z.infer<typeof CreateProjectBody>;

export type UpdateProjectBody = z.infer<typeof UpdateProjectBody>;

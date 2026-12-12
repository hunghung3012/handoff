import { z } from 'zod';
import { RoomBody } from '../rooms/rooms.schema.js';

export const CreateProjectBody = z.object({
  clientId: z.string().min(1),
  name: z.string().trim().min(1).max(160),
  address: z.string().trim().min(1).max(300),
  region: z.string().default('ha-noi'),
  rooms: z.array(RoomBody).default([]),
});

export type CreateProjectBody = z.infer<typeof CreateProjectBody>;

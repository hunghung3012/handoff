import { z } from 'zod';

export const CreateClientBody = z
  .object({
    name: z.string().trim().min(1).max(120),
    phone: z.string().optional(),
    email: z.string().optional(),
  })
  .refine((b) => b.phone || b.email, { message: 'Cần ít nhất SĐT hoặc email' });

export type CreateClientBody = z.infer<typeof CreateClientBody>;

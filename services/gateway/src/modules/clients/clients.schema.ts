import { z } from 'zod';

export const CreateClientBody = z
  .object({
    name: z.string().trim().min(1).max(120),
    phone: z.string().optional(),
    email: z.string().optional(),
    address: z.string().trim().max(300).optional(),
    note: z.string().trim().max(1000).optional(),
  })
  .refine((b) => b.phone || b.email, { message: 'Cần ít nhất SĐT hoặc email' });

export type CreateClientBody = z.infer<typeof CreateClientBody>;

/** Thợ sửa danh bạ khách. Gửi '' để xoá SĐT / email / địa chỉ / ghi chú; vẫn phải còn SĐT hoặc email. */
export const UpdateClientBody = z.object({
  name: z.string().trim().min(1).max(120).optional(),
  phone: z.string().optional(),
  email: z.string().optional(),
  address: z.string().trim().max(300).optional(),
  note: z.string().trim().max(1000).optional(),
});
export type UpdateClientBody = z.infer<typeof UpdateClientBody>;

/** Khách tự sửa hồ sơ của mình (tên thật, địa chỉ). SĐT đăng nhập đã xác thực OTP nên không sửa ở đây. */
export const ClientProfileBody = z.object({
  displayName: z.string().trim().min(1).max(120),
  address: z.string().trim().max(300).optional(),
});

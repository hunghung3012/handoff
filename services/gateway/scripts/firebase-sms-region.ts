/**
 * Cho phép gửi OTP SMS chỉ tới số Việt Nam (chính sách vùng SMS của Firebase Auth; chặn spam SMS ra nước ngoài).
 *   pnpm firebase:sms-vn
 * Không có chính sách này Firebase từ chối gửi mã ("SMS unable to be sent until this region enabled").
 */
import { applicationDefault } from 'firebase-admin/app';
import { loadConfig } from '../src/config.js';

const projectId = loadConfig().FIREBASE_PROJECT_ID;
if (!projectId) throw new Error('Thiếu FIREBASE_PROJECT_ID');
const token = (await applicationDefault().getAccessToken()).access_token;
const r = await fetch(
  `https://identitytoolkit.googleapis.com/admin/v2/projects/${projectId}/config?updateMask=smsRegionConfig`,
  {
    method: 'PATCH',
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json', 'x-goog-user-project': projectId },
    body: JSON.stringify({ smsRegionConfig: { allowlistOnly: { allowedRegions: ['VN'] } } }),
  },
);
const body = (await r.json()) as any;
console.log(r.status, r.ok ? JSON.stringify(body.smsRegionConfig) : body.error?.message);

/**
 * Kiểm cấu hình Firebase bằng service account (GOOGLE_APPLICATION_CREDENTIALS):
 *   pnpm firebase:check
 * In: project, cách đăng nhập đang bật (Google, Phone + số test), domain được phép, số user, app web/android.
 * Không in khoá.
 */
import { applicationDefault, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { loadConfig } from '../src/config.js';

const projectId = loadConfig().FIREBASE_PROJECT_ID;
if (!projectId) throw new Error('Thiếu FIREBASE_PROJECT_ID trong services/gateway/.env');
const credential = applicationDefault();
initializeApp({ credential, projectId });
const token = (await credential.getAccessToken()).access_token;

async function get(url: string) {
  const r = await fetch(url, { headers: { authorization: `Bearer ${token}`, 'x-goog-user-project': projectId } });
  return { status: r.status, body: (await r.json()) as any };
}

const cfg = await get(`https://identitytoolkit.googleapis.com/admin/v2/projects/${projectId}/config`);
if (cfg.status !== 200) {
  console.log('Đọc cấu hình Auth lỗi', cfg.status, cfg.body.error?.message);
} else {
  const c = cfg.body;
  const google = await get(`https://identitytoolkit.googleapis.com/admin/v2/projects/${projectId}/defaultSupportedIdpConfigs/google.com`);
  console.log(JSON.stringify({
    project: projectId,
    phone: c.signIn?.phoneNumber?.enabled ?? false,
    phoneTestNumbers: Object.keys(c.signIn?.phoneNumber?.testPhoneNumbers ?? {}),
    email: c.signIn?.email?.enabled ?? false,
    google: google.status === 200 ? google.body.enabled === true : `chưa bật (${google.status})`,
    authorizedDomains: c.authorizedDomains,
  }, null, 2));
}
const users = await getAuth().listUsers(5);
console.log('Số user (≤5):', users.users.length);
const apps = await get(`https://firebase.googleapis.com/v1beta1/projects/${projectId}:searchApps`);
console.log('App đã đăng ký:', apps.status === 200 ? (apps.body.apps ?? []).map((a: any) => `${a.platform} ${a.displayName ?? ''}`) : apps.body.error?.message);

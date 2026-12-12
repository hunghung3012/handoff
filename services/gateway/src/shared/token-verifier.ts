import { AppError } from './errors.js';

/** Danh tính đã xác minh từ ID token (Firebase Auth). Vai trò KHÔNG nằm ở đây: lấy từ bảng users. */
export interface VerifiedIdentity {
  uid: string;
  /** Số điện thoại đã OTP (E.164 do Firebase trả). */
  phone?: string;
  /** Email chỉ có khi email_verified. */
  email?: string;
  /** Cách đăng nhập (firebase.sign_in_provider): 'phone' | 'google.com' | 'password' ... */
  provider: string;
}

export interface TokenVerifier {
  verify(idToken: string): Promise<VerifiedIdentity>;
}

/**
 * Firebase Admin: chứng chỉ từ GOOGLE_APPLICATION_CREDENTIALS (file service account ở .secrets/, không commit).
 * Khởi tạo lười để AUTH_MODE=dev và test không cần file đó.
 */
export function createFirebaseVerifier(projectId?: string): TokenVerifier {
  let ready: Promise<import('firebase-admin/auth').Auth> | undefined;
  async function auth() {
    ready ??= (async () => {
      const { initializeApp, getApps, applicationDefault } = await import('firebase-admin/app');
      const { getAuth } = await import('firebase-admin/auth');
      const app = getApps()[0] ?? initializeApp({ credential: applicationDefault(), ...(projectId ? { projectId } : {}) });
      return getAuth(app);
    })();
    return ready;
  }
  return {
    async verify(idToken) {
      let t;
      try {
        t = await (await auth()).verifyIdToken(idToken, true);
      } catch (e) {
        throw new AppError('UNAUTHORIZED', `Token không hợp lệ hoặc đã hết hạn (${(e as { code?: string }).code ?? 'lỗi'})`);
      }
      return {
        uid: t.uid,
        ...(t.phone_number ? { phone: t.phone_number } : {}),
        ...(t.email && t.email_verified ? { email: t.email } : {}),
        provider: t.firebase?.sign_in_provider ?? 'unknown',
      };
    },
  };
}

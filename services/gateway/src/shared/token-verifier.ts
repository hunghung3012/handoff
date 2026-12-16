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

/** Phần của ID token Firebase mà gateway dùng (khớp DecodedIdToken của firebase-admin). */
export interface DecodedToken {
  uid: string;
  /** Giây (epoch) lúc người dùng đăng nhập; giữ nguyên khi token tự làm mới. */
  auth_time: number;
  phone_number?: string;
  email?: string;
  email_verified?: boolean;
  firebase?: { sign_in_provider?: string };
}

/** Trạng thái tài khoản để biết token đã bị thu hồi chưa (khớp UserRecord của firebase-admin). */
export interface AccountState {
  disabled: boolean;
  /** Token phát trước lúc này coi như bị thu hồi (revokeRefreshTokens). UTC string. */
  tokensValidAfterTime?: string;
}

export interface VerifierOptions {
  /** Kiểm chữ ký + hạn token (firebase-admin verifyIdToken KHÔNG checkRevoked: chỉ dùng chứng chỉ đã cache, không gọi mạng). */
  verifyIdToken(idToken: string): Promise<DecodedToken>;
  /** Hỏi Firebase trạng thái tài khoản (gọi mạng, ~300 ms từ máy dev). */
  getAccount(uid: string): Promise<AccountState>;
  /** Phiên tối đa tính từ lúc đăng nhập (auth_time), ms. */
  maxSessionMs: number;
  /** Nhớ kết quả kiểm thu hồi theo uid bao lâu, ms. */
  revocationTtlMs: number;
  now?: () => number;
}

/**
 * Kiểm ID token cho mỗi request.
 * - Chữ ký + hạn: mọi request, tại chỗ.
 * - Phiên quá [maxSessionMs] kể từ lúc đăng nhập → từ chối (đăng nhập lại).
 * - Thu hồi / khoá tài khoản: hỏi Firebase tối đa 1 lần mỗi uid trong [revocationTtlMs]. Trước đây hỏi ở MỌI request
 *   (verifyIdToken(token, true)) làm mỗi API 10 ms thành ~300 ms. Đổi lại: token bị thu hồi còn dùng được tối đa
 *   revocationTtlMs (docs/03-services/gateway.md#xác-thực).
 */
export function createTokenVerifier(o: VerifierOptions): TokenVerifier {
  const now = o.now ?? Date.now;
  const accounts = new Map<string, { at: number; state: Promise<AccountState> }>();
  function account(uid: string) {
    const hit = accounts.get(uid);
    if (hit && now() - hit.at < o.revocationTtlMs) return hit.state;
    // Lưu cả promise: nhiều request song song của cùng người chỉ hỏi Firebase 1 lần.
    const state = o.getAccount(uid);
    accounts.set(uid, { at: now(), state });
    state.catch(() => accounts.delete(uid));
    return state;
  }
  return {
    async verify(idToken) {
      let t: DecodedToken;
      try {
        t = await o.verifyIdToken(idToken);
      } catch (e) {
        throw new AppError('UNAUTHORIZED', `Token không hợp lệ hoặc đã hết hạn (${(e as { code?: string }).code ?? 'lỗi'})`);
      }
      const authMs = t.auth_time * 1000;
      if (now() - authMs > o.maxSessionMs) {
        throw new AppError('UNAUTHORIZED', `Phiên đăng nhập quá ${Math.round(o.maxSessionMs / 3_600_000)} giờ: đăng nhập lại`);
      }
      let acc: AccountState;
      try {
        acc = await account(t.uid);
      } catch (e) {
        throw new AppError('UNAUTHORIZED', `Không kiểm được tài khoản (${(e as { code?: string }).code ?? 'lỗi'})`);
      }
      if (acc.disabled) throw new AppError('UNAUTHORIZED', 'Tài khoản đã bị khoá');
      if (acc.tokensValidAfterTime && authMs < Date.parse(acc.tokensValidAfterTime)) {
        throw new AppError('UNAUTHORIZED', 'Phiên đăng nhập đã bị thu hồi: đăng nhập lại');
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

/**
 * Firebase Admin: chứng chỉ từ GOOGLE_APPLICATION_CREDENTIALS (file service account ở .secrets/, không commit).
 * Khởi tạo lười để AUTH_MODE=dev và test không cần file đó.
 */
export function createFirebaseVerifier(
  projectId: string | undefined,
  limits: { maxSessionMs: number; revocationTtlMs: number },
): TokenVerifier {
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
  return createTokenVerifier({
    ...limits,
    verifyIdToken: async (idToken) => (await auth()).verifyIdToken(idToken),
    getAccount: async (uid) => {
      const u = await (await auth()).getUser(uid);
      return { disabled: u.disabled, ...(u.tokensValidAfterTime ? { tokensValidAfterTime: u.tokensValidAfterTime } : {}) };
    },
  });
}

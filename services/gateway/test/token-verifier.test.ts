import { describe, expect, it } from 'vitest';
import { createTokenVerifier, type AccountState, type DecodedToken } from '../src/shared/token-verifier.js';

const HOUR = 3_600_000;
const T0 = Date.UTC(2026, 11, 16, 8);

function setup(account: AccountState = { disabled: false }) {
  let now = T0;
  let lookups = 0;
  const tokens: Record<string, DecodedToken> = {
    a: { uid: 'u1', auth_time: T0 / 1000, phone_number: '+84901234567', firebase: { sign_in_provider: 'phone' } },
  };
  const v = createTokenVerifier({
    verifyIdToken: async (t) => {
      const d = tokens[t];
      if (!d) throw Object.assign(new Error('bad'), { code: 'auth/argument-error' });
      return d;
    },
    getAccount: async () => {
      lookups++;
      return account;
    },
    maxSessionMs: 10 * HOUR,
    revocationTtlMs: 5 * 60_000,
    now: () => now,
  });
  return { v, lookups: () => lookups, setNow: (ms: number) => (now = ms), account };
}

describe('createTokenVerifier', () => {
  it('token hợp lệ → danh tính; hỏi Firebase tối đa 1 lần / uid trong 5 phút, kể cả request song song', async () => {
    const s = setup();
    const ids = await Promise.all([s.v.verify('a'), s.v.verify('a'), s.v.verify('a')]);
    expect(ids[0]).toEqual({ uid: 'u1', phone: '+84901234567', provider: 'phone' });
    expect(s.lookups()).toBe(1);
    s.setNow(T0 + 4 * 60_000);
    await s.v.verify('a');
    expect(s.lookups()).toBe(1);
    s.setNow(T0 + 6 * 60_000);
    await s.v.verify('a');
    expect(s.lookups()).toBe(2);
  });

  it('token sai chữ ký / hết hạn → 401', async () => {
    await expect(setup().v.verify('x')).rejects.toMatchObject({ code: 'UNAUTHORIZED' });
  });

  it('quá 10 giờ kể từ lúc đăng nhập → 401, phải đăng nhập lại', async () => {
    const s = setup();
    s.setNow(T0 + 10 * HOUR - 1);
    await expect(s.v.verify('a')).resolves.toMatchObject({ uid: 'u1' });
    s.setNow(T0 + 10 * HOUR + 1);
    await expect(s.v.verify('a')).rejects.toMatchObject({ code: 'UNAUTHORIZED', message: expect.stringContaining('10 giờ') });
  });

  it('tài khoản bị khoá hoặc token bị thu hồi sau lúc đăng nhập → 401', async () => {
    await expect(setup({ disabled: true }).v.verify('a')).rejects.toMatchObject({ code: 'UNAUTHORIZED' });
    const revoked = setup({ disabled: false, tokensValidAfterTime: new Date(T0 + 1000).toUTCString() });
    await expect(revoked.v.verify('a')).rejects.toMatchObject({ message: expect.stringContaining('thu hồi') });
  });
});

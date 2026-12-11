import { describe, expect, it } from 'vitest';
import { normalizeEmail, normalizePhoneVN } from '../src/shared/identity.js';

describe('normalizePhoneVN', () => {
  it.each([
    ['0901234567', '+84901234567'],
    ['090 123 4567', '+84901234567'],
    ['+84 90.123.4567', '+84901234567'],
    ['84901234567', '+84901234567'],
  ])('%s → %s', (input, out) => expect(normalizePhoneVN(input)).toBe(out));

  it.each(['12345', '0123456789', 'abc'])('từ chối %s', (input) =>
    expect(normalizePhoneVN(input)).toBeNull(),
  );
});

describe('normalizeEmail', () => {
  it('chữ thường + bỏ khoảng trắng', () => expect(normalizeEmail(' An@Example.COM ')).toBe('an@example.com'));
  it('từ chối email sai', () => expect(normalizeEmail('an@')).toBeNull());
});

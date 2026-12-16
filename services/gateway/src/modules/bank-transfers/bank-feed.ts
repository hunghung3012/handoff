import type { Config } from '../../config.js';
import { AppError } from '../../shared/errors.js';
import type { BankAccount, BankTransaction } from '../../store/types.js';

/**
 * G4 (ADR-0011): giao dịch tiền vào/ra đã chuẩn hoá, không phụ thuộc nhà cung cấp.
 * Adapter: SePay (sepay.ts), giả lập (dev/test). Thêm Casso/payOS = thêm 1 hàm đổi payload → IncomingTx.
 */
export type IncomingTx = Omit<BankTransaction, 'id' | 'createdAt' | 'requestId' | 'match' | 'note'>;

/** Tài khoản nhận tiền của thợ. Bản hiện tại: 1 tài khoản trong .env; sau này đọc hồ sơ thợ. */
export interface BankAccountSource {
  /** Tài khoản nhận tiền của thợ; chưa cấu hình → undefined. */
  forContractor(uid: string): BankAccount | undefined;
  /** Tài khoản này có phải của hệ thống đang theo dõi không (lọc webhook của tài khoản khác). */
  isKnown(accountNumber: string): boolean;
}

export function envBankAccounts(config: Config): BankAccountSource {
  const { VIETQR_BANK_BIN: bin, VIETQR_ACCOUNT_NO: accountNo, VIETQR_ACCOUNT_NAME: accountName, VIETQR_BANK_NAME: bankName } = config;
  const account: BankAccount | undefined =
    bin && accountNo && accountName ? { bin, accountNo, accountName: accountName.toUpperCase(), ...(bankName ? { bankName } : {}) } : undefined;
  return {
    forContractor: () => account,
    isKnown: (n) => Boolean(account) && n === account!.accountNo,
  };
}

export function requireAccount(src: BankAccountSource, uid: string): BankAccount {
  const a = src.forContractor(uid);
  if (!a) throw new AppError('CONFLICT', 'Chưa cấu hình tài khoản nhận tiền (VIETQR_BANK_BIN, VIETQR_ACCOUNT_NO, VIETQR_ACCOUNT_NAME trong .env)');
  return a;
}

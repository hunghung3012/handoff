import { AppError } from './errors.js';

/** Bảng chuyển trạng thái: from → danh sách to hợp lệ. Xem docs/01-requirements/state-machines.md */
export type Transitions<S extends string> = Partial<Record<S, readonly S[]>>;

export function assertTransition<S extends string>(table: Transitions<S>, from: S, to: S): void {
  if (!(table[from] ?? []).includes(to)) {
    throw new AppError('INVALID_TRANSITION', `Không thể chuyển từ '${from}' sang '${to}'`);
  }
}

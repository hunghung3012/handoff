import { EventEmitter } from 'node:events';

/**
 * G4: báo thay đổi chuyển khoản cho người đang mở màn hình (SSE), thay cho hỏi lại định kỳ (polling).
 *
 * Bản hiện tại chạy trong 1 tiến trình gateway. Chạy nhiều bản gateway sau load balancer thì thay lớp này bằng
 * Postgres LISTEN/NOTIFY hoặc Redis pub/sub, giữ nguyên interface (ADR-0011).
 */
export type TransferEvent =
  | { type: 'request'; requestId: string; status: string }
  | { type: 'transaction'; txId: string; match: string; requestId?: string };

export interface TransferEventBus {
  /** Kênh: `user:<uid>` (thợ tạo yêu cầu) hoặc `account:<số TK>` (tiền vào chưa khớp của tài khoản đó). */
  publish(channel: string, e: TransferEvent): void;
  subscribe(channel: string, fn: (e: TransferEvent) => void): () => void;
}

export function createTransferEventBus(): TransferEventBus {
  const em = new EventEmitter();
  em.setMaxListeners(0); // mỗi màn đang mở là 1 listener
  return {
    publish: (ch, e) => void em.emit(ch, e),
    subscribe(ch, fn) {
      em.on(ch, fn);
      return () => em.off(ch, fn);
    },
  };
}

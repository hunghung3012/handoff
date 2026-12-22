import { EventEmitter } from 'node:events';
import type { Store } from '../../store/store.js';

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
  /** Kênh `user:<uid>` của thợ, `account:<số TK>` của tài khoản nhận và `project:<id>` của dự án. */
  publish(channel: string, e: TransferEvent): void;
  subscribe(channel: string, fn: (e: TransferEvent) => void): () => void;
}

const buses = new WeakMap<Store, TransferEventBus>();

/** G4 [3]: module phát sinh và chuyển khoản dùng chung bus theo store gốc của gateway. */
export function transferEventsFor(store: Store): TransferEventBus {
  let bus = buses.get(store);
  if (!bus) {
    bus = createTransferEventBus();
    buses.set(store, bus);
  }
  return bus;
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

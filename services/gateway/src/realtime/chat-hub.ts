import type { ChatMessageDto } from '../modules/chats/chats.service.js';

/** E7 [4]: sự kiện chat đẩy xuống app qua WebSocket (ADR-0015). Gửi tin vẫn đi HTTP. */
export type ChatEvent =
  | { type: 'message.new'; conversationId: string; message: ChatMessageDto }
  | { type: 'conversation.read'; conversationId: string; uid: string; lastReadSeq: number }
  | { type: 'typing'; conversationId: string; uid: string };

/**
 * E7 [4]: phát sự kiện chat tới các socket đang mở của từng uid. Bản RAM cho 1 instance gateway; chạy nhiều instance
 * thì thay bằng bản dùng Postgres LISTEN/NOTIFY hoặc Redis, giữ nguyên interface (ADR-0015).
 */
export interface ChatHub {
  /** Gắn 1 socket của uid; trả hàm gỡ (gọi khi socket đóng). */
  attach(uid: string, send: (event: ChatEvent) => void): () => void;
  publish(uids: string[], event: ChatEvent): void;
  isOnline(uid: string): boolean;
}

export function createMemoryChatHub(): ChatHub {
  const sockets = new Map<string, Set<(e: ChatEvent) => void>>();
  return {
    attach(uid, send) {
      let set = sockets.get(uid);
      if (!set) sockets.set(uid, (set = new Set()));
      set.add(send);
      return () => {
        set.delete(send);
        if (!set.size) sockets.delete(uid);
      };
    },
    publish(uids, event) {
      for (const uid of new Set(uids)) {
        for (const send of sockets.get(uid) ?? []) {
          try {
            send(event);
          } catch {
            // 1 socket hỏng không chặn các socket khác; socket đó tự gỡ khi đóng.
          }
        }
      }
    },
    isOnline: (uid) => (sockets.get(uid)?.size ?? 0) > 0,
  };
}

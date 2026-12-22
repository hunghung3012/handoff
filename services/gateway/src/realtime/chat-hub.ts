import type { AssistantStreamEvent } from '../clients/python.js';
import type { ChatMessageDto } from '../modules/chats/chats.service.js';
import type { ImportFileView } from '../modules/material-imports/import-files.js';

/**
 * E7 [4]: sự kiện đẩy xuống app qua WebSocket (ADR-0015). Gửi tin vẫn đi HTTP.
 * Hub dùng chung cho mọi sự kiện realtime của 1 người dùng (chat thợ↔khách, tiến trình trợ lý AI C5…).
 */
export type ChatEvent =
  /** C6 [1]: trạng thái file chỉ gửi cho thợ chủ phiên nhập. */
  | { type: 'import.file'; scope: 'import'; importId: string; file: ImportFileView; removed?: boolean }
  | { type: 'message.new'; conversationId: string; message: ChatMessageDto }
  | { type: 'conversation.read'; conversationId: string; uid: string; lastReadSeq: number }
  | { type: 'typing'; conversationId: string; uid: string }
  /** C5 [4]: 1 sự kiện tiến trình của lượt trợ lý đang chạy (`seq` tăng dần trong 1 `turnId`). */
  | (AssistantTurnTarget & { type: 'assistant.progress'; turnId: string; seq: number; event: AssistantStreamEvent })
  /** C5 [4]: lượt trợ lý kết thúc (xong hoặc lỗi); kết quả thật vẫn ở response HTTP. */
  | (AssistantTurnTarget & { type: 'assistant.done'; turnId: string });

/** C5 [8]: lượt trợ lý thuộc chat gợi ý vật liệu (`conversationId`) hay nhập vật liệu qua AI (`importId`). */
export type AssistantTurnTarget = { scope: 'chat'; conversationId: string } | { scope: 'import'; importId: string };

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

/**
 * C5 [4]: chuyển sự kiện tiến trình của 1 lượt trợ lý xuống socket của `uids`. Gom `text` / `thinking` liền nhau
 * trong `flushMs` (bớt tin WS); sự kiện khác đẩy ngay (sau khi đẩy phần đang gom, giữ thứ tự).
 */
export function assistantProgressRelay(hub: ChatHub, uids: string[], target: AssistantTurnTarget, turnId: string, flushMs = 100) {
  let seq = 0;
  let buf: AssistantStreamEvent | null = null;
  let timer: ReturnType<typeof setTimeout> | null = null;
  const send = (event: AssistantStreamEvent) =>
    hub.publish(uids, { type: 'assistant.progress', ...target, turnId, seq: ++seq, event });
  const flush = () => {
    if (timer) clearTimeout(timer);
    timer = null;
    if (buf) send(buf);
    buf = null;
  };
  return {
    onEvent(e: AssistantStreamEvent) {
      if (e.type !== 'text' && e.type !== 'thinking') {
        flush();
        return send(e);
      }
      if (buf && buf.type !== e.type) flush();
      buf = buf ? { ...buf, delta: String(buf.delta ?? '') + String(e.delta ?? '') } : { ...e };
      timer ??= setTimeout(flush, flushMs);
    },
    /** Đẩy nốt phần đang gom rồi báo hết lượt. */
    done() {
      flush();
      hub.publish(uids, { type: 'assistant.done', ...target, turnId });
    },
  };
}

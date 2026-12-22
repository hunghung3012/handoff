import type { Deps } from '../../deps.js';
import { conversationForUser, projectForUser } from '../../shared/access.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { sha256Hex } from '../../storage/file-storage.js';
import type { ChatAttachment, ChatConversation, ChatMessage, Client, SystemPayload } from '../../store/types.js';
import { CHAT_LIMITS, type SendMessageBody } from './chats.schema.js';

type Role = 'contractor' | 'client';
type SystemInput = Omit<SystemPayload, 'projectId' | 'projectName'> & { txId: string };

/** Định dạng ảnh chat nhận (theo Cloudinary / sniff, không tin đuôi file). */
const IMAGE_FORMATS = new Set(['jpg', 'jpeg', 'png', 'webp', 'heic', 'heif']);

const PREVIEW_MAX = 80;

/** E7 [3]: tệp gửi cho app (không lộ publicId). Ảnh có thumbUrl ký không hết hạn. */
export type AttachmentDto = ReturnType<ReturnType<typeof chatsService>['attachmentDto']>;
export type ChatMessageDto = Awaited<ReturnType<ReturnType<typeof chatsService>['messageDto']>>;

/**
 * E7 [3]: nhắn tin thợ ↔ khách (ADR-0015). 1 cuộc = 1 dòng khách trong danh bạ của thợ.
 * Tin bất biến; mốc đã đọc là seq lớn nhất đã đọc, mỗi bên 1 cột trên cuộc (kiểu Chatwoot).
 * G4 [4]: tin thường và tin hệ thống dùng chung đường lưu và phát sự kiện.
 */
export function chatsService({ store, files, chatHub }: Deps) {
  type ReadField = 'contractorLastReadSeq' | 'clientLastReadSeq';
  const myReadField = (role: Role): ReadField => (role === 'contractor' ? 'contractorLastReadSeq' : 'clientLastReadSeq');
  const peerReadField = (role: Role): ReadField => (role === 'contractor' ? 'clientLastReadSeq' : 'contractorLastReadSeq');

  /** Lấy hoặc tạo cuộc cho 1 dòng khách. Gọi song song: UNIQUE(client_id) chặn trùng, đọc lại bản đã có. */
  async function getOrCreate(client: Client): Promise<ChatConversation> {
    const found = await store.chatConversations.getByClientId(client.id);
    if (found) return found;
    try {
      return await store.chatConversations.create({
        contractorId: client.contractorId,
        clientId: client.id,
        contractorLastReadSeq: 0,
        clientLastReadSeq: 0,
        lastMessageSeq: 0,
      });
    } catch (e) {
      const again = await store.chatConversations.getByClientId(client.id);
      if (again) return again;
      throw e;
    }
  }

  function attachmentDto(a: ChatAttachment) {
    return {
      id: a.id,
      kind: a.kind,
      ...(a.kind === 'image' ? { thumbUrl: files.thumbnailUrl(a).url } : {}),
      ...(a.width !== undefined ? { width: a.width } : {}),
      ...(a.height !== undefined ? { height: a.height } : {}),
      bytes: a.bytes,
      format: a.format,
      ...(a.mime ? { mime: a.mime } : {}),
      ...(a.fileName ? { fileName: a.fileName } : {}),
      ...(a.durationMs !== undefined ? { durationMs: a.durationMs } : {}),
    };
  }

  /** G4 [4]: lịch sử và WebSocket cùng trả dữ liệu thanh toán của tin hệ thống. */
  async function messageDtos(ms: ChatMessage[]) {
    const atts = await store.chatAttachments.listByMessageIds(ms.map((m) => m.id));
    return ms.map((m) => ({
      id: m.id,
      seq: m.seq,
      conversationId: m.conversationId,
      senderUid: m.senderUid,
      senderRole: m.senderRole,
      clientMsgId: m.clientMsgId,
      ...(m.text !== undefined ? { text: m.text } : {}),
      ...(m.senderRole === 'system' && m.system ? { system: m.system } : {}),
      attachments: atts.filter((a) => a.messageId === m.id).map(attachmentDto),
      createdAt: m.createdAt,
    }));
  }

  async function messageDto(m: ChatMessage) {
    return (await messageDtos([m]))[0]!;
  }

  function preview(m: ChatMessage, atts: ChatAttachment[]) {
    if (m.text) return m.text.length > PREVIEW_MAX ? `${m.text.slice(0, PREVIEW_MAX)}…` : m.text;
    const images = atts.filter((a) => a.kind === 'image').length;
    if (images > 1) return `[${images} ảnh]`;
    if (images === 1) return '[Ảnh]';
    return '';
  }

  /** Thông tin 1 cuộc theo góc nhìn người gọi. */
  async function summary(user: AuthUser, conv: ChatConversation, client: Client, role: Role) {
    let peer: { name: string; phone?: string; hasAccount: boolean };
    let projects: { id: string; name: string }[];
    if (role === 'contractor') {
      peer = { name: client.name, ...(client.phoneE164 ? { phone: client.phoneE164 } : {}), hasAccount: !!client.linkedUid };
      projects = (await store.projects.listByContractor(conv.contractorId)).filter((p) => p.clientId === client.id);
    } else {
      const profile = await store.contractors.get(conv.contractorId);
      peer = {
        name: profile?.companyName || profile?.displayName || 'Thợ',
        ...(profile?.phoneE164 ? { phone: profile.phoneE164 } : {}),
        hasAccount: true,
      };
      projects = (await store.projects.listByClientUid(user.uid)).filter(
        (p) => p.contractorId === conv.contractorId && p.clientId === client.id,
      );
    }
    const last = conv.lastMessageSeq > 0 ? await store.chatMessages.last(conv.id) : undefined;
    const lastAtts = last ? await store.chatAttachments.listByMessageIds([last.id]) : [];
    const myRead = conv[myReadField(role)];
    return {
      id: conv.id,
      clientId: conv.clientId,
      contractorId: conv.contractorId,
      peer,
      projects: projects.map((p) => ({ id: p.id, name: p.name })),
      lastMessage: last
        ? { seq: last.seq, preview: preview(last, lastAtts), senderUid: last.senderUid, createdAt: last.createdAt }
        : null,
      unread: await store.chatMessages.countUnread(conv.id, user.uid, myRead),
      myLastReadSeq: myRead,
      peerLastReadSeq: conv[peerReadField(role)],
    };
  }

  /** uid của 2 bên (khách chưa vào app thì chỉ có thợ). */
  const participants = (conv: ChatConversation, client: Client) => [conv.contractorId, ...(client.linkedUid ? [client.linkedUid] : [])];

  /** G4 [4]: lưu tin và mốc cuộc chat cùng transaction, chỉ phát tin mới sau commit. */
  async function saveMessage(
    conv: ChatConversation,
    client: Client,
    data: Omit<ChatMessage, 'id' | 'conversationId' | 'seq' | 'createdAt'>,
    attachmentIds: string[] = [],
  ) {
    let saved: ChatMessage;
    let inserted = false;
    try {
      saved = await store.transaction(async (s) => {
        const msg = await s.chatMessages.create({ ...data, conversationId: conv.id });
        inserted = true;
        if (attachmentIds.length) await s.chatAttachments.setMessage(attachmentIds, msg.id);
        const cur = (await s.chatConversations.get(conv.id)) ?? conv;
        // Tin hệ thống chưa được bên nào đọc. Tin thường đánh dấu đã đọc cho người gửi.
        const field = msg.senderRole === 'system' ? undefined : myReadField(msg.senderRole);
        await s.chatConversations.update(conv.id, {
          lastMessageSeq: Math.max(cur.lastMessageSeq, msg.seq),
          lastMessageAt: msg.createdAt,
          ...(field ? { [field]: Math.max(cur[field], msg.seq) } : {}),
        });
        return msg;
      });
    } catch (e) {
      // Store RAM không rollback. Lỗi sau khi tạo tin không phải lỗi trùng mã.
      if (inserted) throw e;
      // UNIQUE chặn hai lần gửi cùng mã. Chỉ coi là trùng khi tìm được đúng tin đã lưu.
      const dup = await store.chatMessages.findByClientMsgId(conv.id, data.senderUid, data.clientMsgId);
      if (dup) return { message: await messageDto(dup), created: false, conv, client };
      throw e;
    }
    const message = await messageDto(saved);
    chatHub.publish(participants(conv, client), { type: 'message.new', conversationId: conv.id, message });
    return { message, created: true, conv, client };
  }

  return {
    attachmentDto,
    messageDto,
    participants,

    /** Thợ: cuộc đã có tin. Khách: mọi thợ đã nhận lời mời (tạo cuộc nếu chưa có). Tin mới nhất trước. */
    async list(user: AuthUser) {
      let rows: { conv: ChatConversation; client: Client; role: Role }[];
      if (user.role === 'contractor') {
        const convs = (await store.chatConversations.listByContractor(user.uid)).filter((c) => c.lastMessageSeq > 0);
        rows = [];
        for (const conv of convs) {
          const client = await store.clients.get(conv.clientId);
          if (client) rows.push({ conv, client, role: 'contractor' });
        }
      } else {
        const clients = await store.clients.listByLinkedUid(user.uid);
        rows = await Promise.all(clients.map(async (client) => ({ conv: await getOrCreate(client), client, role: 'client' as const })));
      }
      rows.sort((a, b) => b.conv.lastMessageSeq - a.conv.lastMessageSeq || b.conv.createdAt.localeCompare(a.conv.createdAt));
      return Promise.all(rows.map((r) => summary(user, r.conv, r.client, r.role)));
    },

    async unreadCount(user: AuthUser) {
      const items = await this.list(user);
      return { total: items.reduce((s, x) => s + x.unread, 0) };
    },

    async byClient(user: AuthUser, clientId: string) {
      const client = await store.clients.get(clientId);
      if (!client || client.contractorId !== user.uid) throw new AppError('NOT_FOUND', 'Không tìm thấy khách hàng');
      return summary(user, await getOrCreate(client), client, 'contractor');
    },

    async byProject(user: AuthUser, projectId: string) {
      const p = await projectForUser(store, user, projectId);
      const client = await store.clients.get(p.clientId);
      const role: Role = p.contractorId === user.uid ? 'contractor' : 'client';
      if (!client || (role === 'client' && client.linkedUid !== user.uid)) {
        throw new AppError('NOT_FOUND', 'Không tìm thấy cuộc trò chuyện');
      }
      return summary(user, await getOrCreate(client), client, role);
    },

    async get(user: AuthUser, id: string) {
      const { conv, client, role } = await conversationForUser(store, user, id);
      return summary(user, conv, client, role);
    },

    async messages(user: AuthUser, id: string, q: { before?: number; after?: number; limit: number }) {
      const { conv } = await conversationForUser(store, user, id);
      const rows = await store.chatMessages.page(conv.id, { ...q, limit: q.limit + 1 });
      const hasMore = rows.length > q.limit;
      // before / mặc định: thừa 1 tin cũ nhất ở đầu; after: thừa 1 tin mới nhất ở cuối.
      const page = !hasMore ? rows : q.after === undefined ? rows.slice(1) : rows.slice(0, q.limit);
      return { items: await messageDtos(page), hasMore };
    },

    /** Tải ảnh lên trước khi gửi (kiểu Mattermost): trả id, chưa gắn tin. */
    async upload(user: AuthUser, id: string, parts: { data: Buffer; mime?: string }[]) {
      const { conv } = await conversationForUser(store, user, id);
      if (!parts.length) throw new AppError('VALIDATION_ERROR', 'Chưa có ảnh (trường file)');
      if (parts.length > CHAT_LIMITS.attachmentsPerMessage) {
        throw new AppError('VALIDATION_ERROR', `Tối đa ${CHAT_LIMITS.attachmentsPerMessage} ảnh mỗi lần`);
      }
      for (const p of parts) {
        if (p.data.length > CHAT_LIMITS.imageMaxBytes) throw new AppError('PAYLOAD_TOO_LARGE', 'Ảnh quá 10 MB');
      }
      const out: ChatAttachment[] = [];
      for (const p of parts) {
        const sha256 = sha256Hex(p.data);
        const f = await files.upload(p.data, { folder: `handoff/chats/${conv.id}/image`, publicId: sha256, resourceType: 'image' });
        if (!IMAGE_FORMATS.has(f.format.toLowerCase())) {
          await files.delete(f.publicId);
          throw new AppError('VALIDATION_ERROR', `Định dạng ảnh '${f.format}' không hỗ trợ`);
        }
        out.push(
          await store.chatAttachments.create({
            conversationId: conv.id,
            uploadedBy: user.uid,
            kind: 'image',
            publicId: f.publicId,
            resourceType: f.resourceType,
            version: f.version,
            format: f.format,
            bytes: f.bytes,
            ...(f.width ? { width: f.width } : {}),
            ...(f.height ? { height: f.height } : {}),
            ...(p.mime ? { mime: p.mime } : {}),
            sha256,
          }),
        );
      }
      return out.map(attachmentDto);
    },

    /** G4 [4]: mỗi giao dịch có một tin trong cuộc của khách đã nhận lời mời dự án. */
    async postSystem(projectId: string, { txId, ...payload }: SystemInput) {
      const project = await store.projects.get(projectId);
      if (!project?.clientUid) throw new AppError('NOT_FOUND', 'Không tìm thấy dự án có khách đã nhận lời mời');
      const client = await store.clients.get(project.clientId);
      if (!client || client.contractorId !== project.contractorId || client.linkedUid !== project.clientUid) {
        throw new AppError('NOT_FOUND', 'Không tìm thấy khách của dự án');
      }
      const conv = await getOrCreate(client);
      return saveMessage(conv, client, {
        senderRole: 'system',
        senderUid: 'system',
        clientMsgId: `pay-${txId}`,
        text: `Đã nhận ${payload.amountVnd.toLocaleString('vi-VN')} đ · ${payload.label} · ${project.name}`,
        system: { ...payload, projectId, projectName: project.name },
      });
    },

    /** G4 [4]: tin thường không được trả lời tin hệ thống. Trùng clientMsgId trả tin cũ. */
    async send(user: AuthUser, id: string, body: SendMessageBody) {
      const { conv, client, role } = await conversationForUser(store, user, id);
      const existing = await store.chatMessages.findByClientMsgId(conv.id, user.uid, body.clientMsgId);
      if (existing) return { message: await messageDto(existing), created: false, conv, client };
      if (!body.text && !body.attachmentIds.length) throw new AppError('VALIDATION_ERROR', 'Tin nhắn trống');
      if (body.replyToId) {
        const target = await store.chatMessages.get(body.replyToId);
        if (!target || target.conversationId !== conv.id || target.senderRole === 'system') {
          throw new AppError('VALIDATION_ERROR', 'Không tìm thấy tin nhắn để trả lời');
        }
      }
      for (const aid of body.attachmentIds) {
        const a = await store.chatAttachments.get(aid);
        if (!a || a.conversationId !== conv.id || a.uploadedBy !== user.uid || a.messageId) {
          throw new AppError('VALIDATION_ERROR', `Tệp ${aid} không gửi được`);
        }
      }
      return saveMessage(conv, client, {
        senderUid: user.uid,
        senderRole: role,
        clientMsgId: body.clientMsgId,
        ...(body.text ? { text: body.text } : {}),
      }, body.attachmentIds);
    },

    /** Đánh dấu đã đọc tới seq (không lùi, không vượt tin cuối). `changed` để bước [4] phát sự kiện. */
    async read(user: AuthUser, id: string, seq: number) {
      const { conv, client, role } = await conversationForUser(store, user, id);
      const field = myReadField(role);
      const next = Math.min(seq, conv.lastMessageSeq);
      if (next <= conv[field]) return { lastReadSeq: conv[field], changed: false, conv, client };
      await store.chatConversations.update(conv.id, { [field]: next });
      return { lastReadSeq: next, changed: true, conv, client };
    },

    async attachmentUrl(user: AuthUser, attachmentId: string) {
      const a = await store.chatAttachments.get(attachmentId);
      if (!a) throw new AppError('NOT_FOUND', 'Không tìm thấy tệp');
      await conversationForUser(store, user, a.conversationId);
      // Tệp chưa gửi: chỉ người tải lên xem.
      if (!a.messageId && a.uploadedBy !== user.uid) throw new AppError('NOT_FOUND', 'Không tìm thấy tệp');
      return files.originalUrl({ publicId: a.publicId, format: a.format, resourceType: a.resourceType });
    },
  };
}

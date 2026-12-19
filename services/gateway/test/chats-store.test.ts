import { describe, expect, it } from 'vitest';
import { testStore } from './helpers.js';

/** E7 [1]: cùng hợp đồng lưu trữ chạy trên memory và Postgres. */
describe('chat store', () => {
  it('lấy cuộc theo khách và phân trang tin theo thứ tự', async () => {
    const store = await testStore();
    const client = await store.clients.create({ contractorId: 'tho', name: 'Khách', linkedUid: 'kh' });
    expect(await store.clients.listByLinkedUid('kh')).toEqual([client]);
    const conv = await store.chatConversations.create({
      contractorId: 'tho', clientId: client.id, contractorLastReadSeq: 0, clientLastReadSeq: 0, lastMessageSeq: 0,
    });
    expect(await store.chatConversations.getByClientId(client.id)).toEqual(conv);
    expect(await store.chatConversations.listByClientIds([client.id])).toEqual([conv]);
    expect(await store.chatConversations.listByContractor('tho')).toEqual([conv]);
    const send = (senderUid: string, clientMsgId: string) => store.chatMessages.create({
      conversationId: conv.id, senderUid, senderRole: senderUid === 'tho' ? 'contractor' : 'client', clientMsgId, text: clientMsgId,
    });
    const a = await send('tho', 'a');
    const b = await send('kh', 'b');
    const c = await send('tho', 'c');
    const d = await send('kh', 'd');
    expect(a.seq).toBeLessThan(b.seq);
    expect(await store.chatMessages.page(conv.id, { before: d.seq, limit: 2 })).toEqual([b, c]);
    expect(await store.chatMessages.page(conv.id, { after: a.seq, limit: 2 })).toEqual([b, c]);
    expect(await store.chatMessages.page(conv.id, { limit: 2 })).toEqual([c, d]);
    expect(await store.chatMessages.countUnread(conv.id, 'tho', a.seq)).toBe(2);
    expect(await store.chatMessages.findByClientMsgId(conv.id, 'kh', 'b')).toEqual(b);
    expect(await store.chatMessages.last(conv.id)).toEqual(d);
    const attachment = await store.chatAttachments.create({
      conversationId: conv.id, uploadedBy: 'kh', kind: 'image', publicId: 'photo', resourceType: 'image',
      version: 1, format: 'jpg', bytes: 100, sha256: 'abc',
    });
    await store.chatAttachments.setMessage([attachment.id], d.id);
    expect(await store.chatAttachments.listByMessageIds([d.id])).toEqual([{ ...attachment, messageId: d.id }]);
    expect(await store.chatConversations.update(conv.id, { clientLastReadSeq: d.seq })).toMatchObject({ clientLastReadSeq: d.seq });
  });
});

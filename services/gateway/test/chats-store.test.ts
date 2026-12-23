import { describe, expect, it } from 'vitest';
import type { SystemPayload } from '../src/store/types.js';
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

  /** G4 [1]: kiểm tra cả hai cột JSON khi đọc lại qua Store. */
  it('lưu bằng chứng tiền mặt và tin hệ thống thanh toán', async () => {
    const store = await testStore();
    const client = await store.clients.create({ contractorId: 'tho', name: 'Khách', linkedUid: 'kh' });
    const conv = await store.chatConversations.create({
      contractorId: 'tho', clientId: client.id, contractorLastReadSeq: 0, clientLastReadSeq: 0, lastMessageSeq: 0,
    });
    const project = await store.projects.create({
      contractorId: 'tho', clientId: client.id, clientUid: 'kh', name: 'Nhà phố',
      address: 'Hà Nội', region: 'HN', regionSource: 'manual', status: 'contracted', rooms: [],
    });
    const request = await store.transferRequests.create({
      createdBy: 'tho', projectId: project.id, code: 'HD7K2Q9X', description: 'Phát sinh #2',
      bank: { bin: '970422', accountNo: '123456', accountName: 'THO' }, qrPayload: 'qr', qrAmountVnd: 500000,
      amountVnd: 1500000, receivedVnd: 1000000, remainingVnd: 500000, overVnd: 0, status: 'partial',
    });
    const proof = { photoIds: ['anh-1', 'anh-2'], note: 'Nhận tại công trình', recordedBy: 'tho' };
    const { tx } = await store.bankTransactions.insertIfNew({
      provider: 'cash', providerTxId: 'cash-1', gateway: 'Tiền mặt', accountNumber: request.bank.accountNo,
      direction: 'in', amountVnd: 1000000, content: proof.note, transactionAt: '2026-12-22T09:00:00.000Z',
      requestId: request.id, match: 'matched', proof, raw: { cash: true },
    });
    expect(await store.bankTransactions.listByRequest(request.id)).toMatchObject([{ provider: 'cash', proof }]);

    const system: SystemPayload = {
      type: 'payment', projectId: project.id, projectName: project.name, label: request.description,
      method: 'cash', amountVnd: tx.amountVnd, receivedVnd: request.receivedVnd, totalVnd: request.amountVnd,
      remainingVnd: request.remainingVnd, status: request.status, requestId: request.id, code: request.code,
      transactionAt: tx.transactionAt, note: proof.note,
    };
    await store.chatMessages.create({
      conversationId: conv.id, senderUid: 'system', senderRole: 'system', clientMsgId: `pay-${tx.id}`, system,
    });
    expect(await store.chatMessages.last(conv.id)).toMatchObject({ senderRole: 'system', system });
  });
});

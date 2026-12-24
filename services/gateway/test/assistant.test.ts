import { describe, expect, it } from 'vitest';
import { KHACH, THO, fakeJpeg, multipart, post, setupEstimate, testApp } from './helpers.js';

describe('C5: chat AI gợi ý vật liệu', () => {
  it('hỏi → gợi ý (có thẻ vật liệu tra lại catalog) → thợ sửa → xác nhận → hỏi ảnh → chọn ảnh → chốt cho khách xem', async () => {
    const app = await testApp();
    const { project, roomId } = await setupEstimate(app);
    const c = await post(app, `/v1/projects/${project.id}/assistant/conversations`, THO, { title: 'Phòng ngủ' });
    expect(c.statusCode).toBe(201);
    const id = c.json().id;
    expect(c.json()).toMatchObject({ status: 'active', stage: 'gather', messages: [], proposal: [] });

    const ask = await post(app, `/v1/assistant/conversations/${id}/messages`, THO, { text: 'Xin chào' });
    expect(ask.json().stage).toBe('gather');
    const bot = ask.json().messages.at(-1);
    expect(bot).toMatchObject({ role: 'assistant', promptVersion: 'material-advisor/test' });
    expect(bot.contents.map((x: { type: string }) => x.type)).toEqual(['text', 'inquiry']);

    const sug = await post(app, `/v1/assistant/conversations/${id}/messages`, THO, { text: 'Trung bình, gợi ý giúp' });
    const d = sug.json();
    expect(d.stage).toBe('review');
    expect(d.proposal).toHaveLength(1);
    expect(d.proposal[0]).toMatchObject({ roomId, room: 'Phòng ngủ', resourceId: 'tile_floor', materialId: 'gach-lat-nen:abc',
      material: { name: 'Gạch lát ceramic 60*60 cm', unitPrice: 158000, resourceId: 'tile_floor' } });
    expect(d.proposal[0].alternativeMaterials[0].id).toBe('gach-lat-nen:xyz');
    const card = d.messages.at(-1).contents.find((x: { type: string }) => x.type === 'materials');
    expect(card.dropped).toEqual(['WC: mã x không có trong catalog']);

    // Thợ đổi gạch + thêm sơn tường → dòng đổi đánh dấu editedByUser; sai tài nguyên → 400.
    const put = (items: object[]) => app.inject({ method: 'PUT', url: `/v1/assistant/conversations/${id}/proposal`, headers: THO, payload: { items } });
    const bad = await put([{ roomId, surface: 'floor', work: 'tile', resourceId: 'tile_floor', materialId: 'son-noi-that:k' }]);
    expect(bad.statusCode).toBe(400);
    const edited = await put([
      { roomId, surface: 'floor', work: 'tile', resourceId: 'tile_floor', materialId: 'gach-lat-nen:xyz' },
      { roomId, surface: 'wall', work: 'paint', resourceId: 'paint_interior', materialId: 'son-noi-that:k' },
    ]);
    expect(edited.json().proposal.map((x: { editedByUser?: boolean }) => x.editedByUser)).toEqual([true, true]);

    // Gợi ý lại: AI giữ dòng thợ đã sửa.
    const again = await post(app, `/v1/assistant/conversations/${id}/messages`, THO, { text: 'gợi ý thêm' });
    expect(again.json().proposal.some((x: { materialId: string }) => x.materialId === 'son-noi-that:k')).toBe(true);

    const conf = await post(app, `/v1/assistant/conversations/${id}/messages`, THO, { event: 'proposal_confirmed' });
    expect(conf.json().stage).toBe('offer_image');
    const offer = conf.json().messages.at(-1).contents;
    expect(offer.at(-1)).toEqual({ type: 'image_offer', options: ['Có, tạo ảnh', 'Không cần'] });
    expect(offer.some((x: { type: string }) => x.type === 'inquiry')).toBe(false); // câu hỏi ảnh hiện bằng nút riêng

    // Khách chưa thấy khi chưa chốt.
    expect((await app.inject({ url: `/v1/projects/${project.id}/assistant/conversations`, headers: KHACH })).json().items).toHaveLength(0);
    expect((await app.inject({ url: `/v1/assistant/conversations/${id}`, headers: KHACH })).statusCode).toBe(404);

    const img = await post(app, `/v1/assistant/conversations/${id}/image`, THO);
    expect(img.json().stage).toBe('offer_image');
    const imgMsg = img.json().messages.at(-1).contents[0];
    expect(imgMsg).toMatchObject({ type: 'retexture_setup', rooms: [{ roomId, surfaces: ['floor', 'wall'], photos: [] }] });
    expect(img.json().imagePhotoId).toBeUndefined();

    expect((await post(app, `/v1/assistant/conversations/${id}/finalize`, KHACH)).statusCode).toBe(403);
    expect((await post(app, `/v1/assistant/conversations/${id}/finalize`, THO)).json().status).toBe('finalized');
    const seen = (await app.inject({ url: `/v1/projects/${project.id}/assistant/conversations`, headers: KHACH })).json().items;
    expect(seen).toHaveLength(1);
    expect(seen[0].proposal[0].material.name).toBeTruthy();
    // Chốt rồi thì không chat tiếp.
    expect((await post(app, `/v1/assistant/conversations/${id}/messages`, THO, { text: 'x' })).statusCode).toBe(409);
  });

  it('gửi ảnh vật liệu (URL ký) → AI mô tả; khách không chat được; tin rỗng → 400; chưa có vật liệu thì không tạo ảnh', async () => {
    const app = await testApp();
    const { project } = await setupEstimate(app);
    const id = (await post(app, `/v1/projects/${project.id}/assistant/conversations`, THO)).json().id;
    const m = multipart({ kind: 'survey' }, [fakeJpeg('mau-gach')]);
    const photoId = (await app.inject({ method: 'POST', url: `/v1/projects/${project.id}/photos`, headers: { ...THO, ...m.headers }, payload: m.payload })).json().items[0].id;
    const r = await post(app, `/v1/assistant/conversations/${id}/messages`, THO, { text: 'gợi ý giống ảnh này', photoId });
    expect(r.statusCode).toBe(200);
    expect(r.json().messages.at(-2)).toMatchObject({ role: 'user', photoId, photo: { id: photoId } });
    expect(r.json().messages.at(-1).contents[0]).toEqual({ type: 'observation', text: 'Ước lượng: gạch vân đá' });

    expect((await post(app, `/v1/assistant/conversations/${id}/messages`, KHACH, { text: 'x' })).statusCode).toBe(403);
    expect((await post(app, `/v1/assistant/conversations/${id}/messages`, THO, {})).statusCode).toBe(400);
    const id2 = (await post(app, `/v1/projects/${project.id}/assistant/conversations`, THO)).json().id;
    expect((await post(app, `/v1/assistant/conversations/${id2}/image`, THO)).statusCode).toBe(409);
  });

  it('C5 [3]: giữ multi: true trong inquiry và bỏ qua khi không multi', async () => {
    const app = await testApp({
      python: {
        assistantChat: async () => ({
          stage: 'gather',
          message: 'Anh/chị chọn giúp:',
          questions: [
            { id: 'style', text: 'Phong cách?', options: ['Hiện đại', 'Tối giản'], multi: true },
            { id: 'budget', text: 'Phân khúc?', options: ['Tiết kiệm', 'Trung bình'], multi: false },
            { id: 'tone', text: 'Tông màu?', options: ['Sáng', 'Tối'] },
          ],
          proposal: null,
          observations: null,
          dropped: [],
          prompt_version: 'material-advisor/1.5.0',
          model: 'fake:1',
        }),
      },
    });
    const { project } = await setupEstimate(app);
    const id = (await post(app, `/v1/projects/${project.id}/assistant/conversations`, THO)).json().id;
    const r = await post(app, `/v1/assistant/conversations/${id}/messages`, THO, { text: 'Xin chào' });
    expect(r.statusCode).toBe(200);
    const inquiry = r.json().messages.at(-1).contents.find((x: { type: string }) => x.type === 'inquiry');
    expect(inquiry.questions).toEqual([
      { id: 'style', text: 'Phong cách?', options: ['Hiện đại', 'Tối giản'], multi: true },
      { id: 'budget', text: 'Phân khúc?', options: ['Tiết kiệm', 'Trung bình'] },
      { id: 'tone', text: 'Tông màu?', options: ['Sáng', 'Tối'] },
    ]);
    expect('multi' in inquiry.questions[1]).toBe(false);
    expect('multi' in inquiry.questions[2]).toBe(false);
  });
});

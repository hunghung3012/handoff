import { expect, it } from 'vitest';
import { workAdapter } from '../src/modules/assistant/work-adapter.js';
import { fakePython, testApp, setupProject, THO, post, testStore } from './helpers.js';

const common = { code: 'AK.51240', label: 'Lát nhỏ', common_rank: 1, surfaces: [{ surface: 'floor', work: 'AK.51240' }] };
const python = {
  ...fakePython,
  catalogWorkItems: async () => ({ items: [
    { ...common, code: 'BA.18202', surfaces: [] },
    ...Array.from({ length: 72 }, (_, i) => i === 0 ? common :
      { ...common, code: 'T' + i, common_rank: i + 1, surfaces: [{ surface: 'wall', work: 'T' + i }] }),
  ] }),
  catalogWorkItem: async (_region: string, code: string) => ({ resources: code === 'AK.84112' ? [] : [
    { id: 'gach-dd6a8f', category_id: 'gach-lat-nen', kind: 'material' },
    { id: 'gach-2', category_id: 'gach-lat-nen', kind: 'material' },
  ] }),
};

it('C2 [2.4]: giữ khóa cũ trước, tối đa 60, không gửi other và chọn hao phí đầu', async () => {
  const adapter = await workAdapter(python, 'da-nang');
  expect(adapter.works).toHaveLength(60);
  expect(adapter.works.slice(0, 3).map((w) => w.work)).toEqual(['tile', 'paint', 'AK.51240']);
  expect(adapter.works.some((w) => w.work === 'BA.18202')).toBe(false);
  expect(adapter.works[2]!.resources).toEqual(['tile_floor']);
  const line = { roomId: 'r', surface: 'floor' as const, work: common.code, resourceId: 'gach-dd6a8f' };
  expect(adapter.forAI(line).resourceId).toBe('tile_floor');
  expect(adapter.actual(adapter.forAI(line), true)).toMatchObject({ ...line, categoryId: 'gach-lat-nen' });
});

it('C2 [2.4]: đủ tám khóa cũ, bỏ việc không nhóm và phân biệt cùng mã đại diện theo bề mặt', async () => {
  const keys = ['tile', 'paint', 'w3', 'w4', 'w5', 'w6', 'w7', 'w8'];
  const adapter = await workAdapter({
    ...python,
    catalogWorks: async () => ({ items: keys.map((work, i) => ({
      surface: 'floor', work, norm_code: 'L' + i, norm_name: work, materials: [],
    })) }),
    catalogWorkItems: async () => ({ items: [
      { ...common, code: 'A', surfaces: [{ surface: 'ceiling', work: 'paint' }] },
      { ...common, code: 'B', surfaces: [{ surface: 'wall', work: 'B' }] },
    ] }),
    catalogWorkItem: async (_region, code) => ({ resources: [
      { id: 'tile-' + code, category_id: code === 'B' ? null : 'gach-lat-nen', kind: 'material' },
    ] }),
  }, 'da-nang');
  expect(adapter.works.map((x) => x.work)).toEqual([...keys, 'paint']);
  const item = { roomId: 'r', work: 'paint', resourceId: 'tile_floor' };
  expect(adapter.actual({ ...item, surface: 'floor' }, true).resourceId).toBe('tile-L1');
  expect(adapter.actual({ ...item, surface: 'ceiling' }, true).resourceId).toBe('tile-A');
});

it('C2 [2.4]: đọc proposal cũ, gửi mã đại diện và lưu mã thật, giữ dòng thứ hai', async () => {
  const store = await testStore();
  const app = await testApp({ store, python: { ...python, assistantChatStream: async (input) => {
    const { proposal } = input as { proposal: { resource_id: string }[] };
    expect(proposal).toHaveLength(1);
    expect(proposal[0]!.resource_id).toBe('tile_floor');
    return { stage: 'review', message: 'OK', questions: [], proposal: proposal.slice(0, 1), dropped: [] };
  } } });
  const { project } = await setupProject(app);
  const item = { roomId: project.rooms[0]!.id, surface: 'floor' as const, work: common.code,
    resourceId: 'tile_floor', materialId: 'gach-lat-nen:abc' };
  const c = await store.assistantConversations.create({ projectId: project.id, createdBy: 'tho1',
    status: 'active', stage: 'review', messages: [], proposal: [item, { ...item, resourceId: 'gach-2' }] });
  const url = '/v1/assistant/conversations/' + c.id;
  const old = (await app.inject({ url, headers: THO })).json();
  expect(old.proposal[0]).toMatchObject({ resourceId: 'gach-dd6a8f', categoryId: 'gach-lat-nen' });
  expect((await post(app, url + '/messages', THO, { text: 'Kiểm tra' })).statusCode).toBe(200);
  expect((await store.assistantConversations.get(c.id))!.proposal).toMatchObject([
    { resourceId: 'gach-dd6a8f', categoryId: 'gach-lat-nen' },
    { resourceId: 'gach-2', categoryId: 'gach-lat-nen' },
  ]);
});

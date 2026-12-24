import { describe, expect, it, vi } from 'vitest';
import { AppError } from '../src/shared/errors.js';
import type { Store } from '../src/store/store.js';
import { fakeJpeg, fakePython, KHACH, multipart, post, setupContract, setupEstimate, testApp, testStore, THO } from './helpers.js';

const other = { 'x-dev-user': 'tho2:contractor' };
const start = '2026-12-21';
const dates = { start, end: '2026-12-22', workers: 2 };
const options = { workers: 2, workSunday: false };
const preview = { ...options, startDate: start };
const free = { id: 'dry', kind: 'wait', name: 'Chờ khô', days: 2 };
const tasks = [
  { ...dates, ref: 'line:0', laborCong: '777', basis: 'manual' },
  { ...dates, start: dates.end, end: '2026-12-24', ref: 'line:1' },
  { ...dates, start: '2026-12-25', end: '2026-12-26', ref: 'free:dry', name: free.name, kind: free.kind },
];
const create = { ...options, tasks };
const path = (id: string) => '/v1/schedule-tasks/' + id;
type App = Awaited<ReturnType<typeof testApp>>;
const get = async (app: App, url: string, headers = THO) => (await app.inject({ url, headers })).json();
const patch = (app: App, url: string, payload: object, headers: Record<string, string> = THO) =>
  app.inject({ method: 'PATCH', url, headers, payload });
const remove = (app: App, id: string, headers: Record<string, string> = THO) =>
  app.inject({ method: 'DELETE', url: path(id), headers });

/** F1 [6]: kiểm cả payload estimator lẫn dữ liệu đọc lại từ adapter đang chạy. */
async function setup() {
  const store = await testStore();
  const schedulePlan = vi.fn(fakePython.schedulePlan);
  const scheduleShift = vi.fn(fakePython.scheduleShift);
  const app = await testApp({ store, python: { schedulePlan, scheduleShift } });
  const { project, quote, roomId } = await setupContract(app);
  const estimate = (await store.estimates.listByProject(project.id))[0]!;
  const labor = { id: 'worker', kind: 'labor', unit: 'cong', quantity: '6.8' };
  estimate.result.lines[0]!.resources = [labor, { id: 'tile', kind: 'material', quantity: '12' }];
  await store.estimates.update(estimate.id, { result: estimate.result });
  const base = '/v1/projects/' + project.id;
  const url = base + '/schedule';
  const init = async () => {
    const res = await post(app, url, THO, create);
    expect(res.statusCode, res.body).toBe(201);
    return res.json().schedule.tasks as { id: string }[];
  };
  return { app, store, base, url, init, pid: project.id, quote, roomId, labor, schedulePlan, scheduleShift };
}

describe('F1 [6] lịch thi công', () => {
  it('điều khoản tuỳ chọn, PATCH giữ lịch, đổi dự toán thì bỏ ref cũ và nối ref mới khi xem thử', async () => {
    const store = await testStore();
    const schedulePlan = vi.fn(fakePython.schedulePlan);
    const app = await testApp({ store, python: { schedulePlan } });
    const { project, estimate, roomId } = await setupEstimate(app);
    const base = '/v1/projects/' + project.id;
    const schedule = { ...options, order: ['free:dry', 'line:0'], freeTasks: [free], days: { 'line:0': 3 } };
    const q = (await post(app, base + '/quotes', THO, { estimateId: estimate.id, terms: { schedule } })).json();
    const quote = '/v1/quotes/' + q.id;
    const url = quote + '/schedule-preview';
    expect((await patch(app, quote, { terms: { notes: 'Giữ lịch' } })).json().terms.schedule).toEqual(schedule);
    const next = (await post(app, base + '/estimates', THO, {
      items: [{ roomId, surface: 'floor', work: 'tile' }, { roomId, surface: 'wall', work: 'paint' }],
    })).json();
    expect((await patch(app, quote, { estimateId: next.id })).json().terms.schedule).toEqual(schedule);
    const r = await post(app, url, THO, { ...schedule, startDate: start, order: ['free:dry', 'line:0', 'line:4'],
      days: { 'line:0': 3, 'line:4': 2 }, workersByRef: { 'line:1': 5, 'line:4': 3 } });
    expect(r.statusCode, r.body).toBe(200);
    expect(r.json()).toMatchObject({ addedRefs: ['line:1'], removedRefs: ['line:4'],
      tasks: [{ ref: 'free:dry' }, { ref: 'line:0', workDays: 3 }, { ref: 'line:1', workers: 5 }] });
    expect(schedulePlan.mock.calls[0]![0].order).toEqual(['free:dry', 'line:0', 'line:1']);
    // F1 [10]: bề mặt đứng đầu để sơn trần và sơn tường cùng phòng không trùng tên.
    expect(r.json().tasks.map((t: { name: string }) => t.name)).toEqual(['Chờ khô', 'Sàn: test · Phòng ngủ', 'Tường: test · Phòng ngủ']);
    expect((await get(app, quote)).terms.schedule).toEqual(schedule);
    expect(await get(app, base + '/schedule')).toEqual({ schedule: null });
    expect((await post(app, url, KHACH, preview)).statusCode).toBe(403);
    expect((await post(app, url, other, preview)).statusCode).toBe(404);
    expect((await post(app, url, THO, { ...preview, order: ['line:0', 'line:0'] })).statusCode).toBe(400);
    expect((await patch(app, quote, { terms: { schedule: { ...options, freeTasks: Array(51).fill(free) } } })).statusCode).toBe(400);
    const cleared = await patch(app, quote, { terms: { schedule: null } });
    expect(cleared.statusCode).toBe(200);
    expect(cleared.json().terms).not.toHaveProperty('schedule');
    const saved = (await get(app, quote)).terms;
    expect(saved.notes).toBe('Giữ lịch');
    expect(saved).not.toHaveProperty('schedule');
    expect((await post(app, quote + '/send', THO)).statusCode).toBe(200);
    expect((await post(app, url, THO, preview)).statusCode).toBe(409);
  });

  it('preview chuyển nguyên nhân công cũ, tạo đồng thời chỉ một lịch, không sửa snapshot, dự án, % hay đợt', async () => {
    const { store, app, url, base, pid, quote, labor, schedulePlan } = await setup();
    const quotePath = '/v1/quotes/' + quote.id;
    const state = async () => ({
      quote: await store.quotes.get(quote.id), project: await store.projects.get(pid),
      progress: await get(app, base + '/progress'), milestones: await store.milestones.listByProject(pid),
    });
    const before = await state();
    expect(before.quote?.terms).not.toHaveProperty('schedule');
    expect((await post(app, quotePath + '/schedule-preview', THO, preview)).statusCode).toBe(200);
    expect(schedulePlan.mock.calls[0]![0].lines[0]!.labor).toEqual([labor]);
    expect(await get(app, url, KHACH)).toEqual({ schedule: null });
    const results = await Promise.all([post(app, url, THO, create), post(app, url, THO, create)]);
    expect(results.map((r) => r.statusCode).sort()).toEqual([201, 409]);
    const stored = await get(app, url, KHACH);
    expect(stored.schedule.tasks).toMatchObject([
      { kind: 'line', lineIndex: 0, laborCong: '6.8', basis: 'norm', ...dates },
      { kind: 'line', lineIndex: 1, basis: 'default' },
      { kind: 'free', dayKind: 'wait', name: 'Chờ khô' },
    ]);
    expect((await patch(app, path(stored.schedule.tasks[0].id), { end: '2026-12-23', shiftFollowing: true })).statusCode).toBe(200);
    expect(await state()).toEqual(before);
    expect((await get(app, quotePath + '/verify')).intact).toBe(true);
  });

  it('kiểm dòng, ngày, giới hạn và quyền của từng route ghi', async () => {
    const { app, url, init } = await setup();
    for (const list of [
      tasks.slice(1), [...tasks, tasks[0]], [...tasks, { ...dates, ref: 'line:3' }],
      [{ ...tasks[0], end: '2026-12-19' }, ...tasks.slice(1)], Array(201).fill(tasks[0]),
    ]) expect((await post(app, url, THO, { ...options, tasks: list })).statusCode).toBe(400);
    expect((await post(app, url, KHACH, create)).statusCode).toBe(403);
    expect((await post(app, url, other, create)).statusCode).toBe(404);
    expect((await app.inject({ url, headers: other })).statusCode).toBe(404);
    const [line, , extra] = await init();
    expect((await post(app, url + '/tasks', KHACH, {})).statusCode).toBe(403);
    expect((await patch(app, path(line!.id), { workers: 4 }, KHACH)).statusCode).toBe(403);
    expect((await patch(app, path(line!.id), { workers: 4 }, other)).statusCode).toBe(404);
    expect((await remove(app, extra!.id, KHACH)).statusCode).toBe(403);
    for (const input of [{ name: 'khác' }, { done: true }, { workers: 0 }, { start: '2027-01-01' }, { laborCong: '999' }]) {
      expect((await patch(app, path(line!.id), input)).statusCode).toBe(400);
    }
    expect((await remove(app, line!.id)).statusCode).toBe(409);
  });

  it('lấy % hiện tại, ưu tiên done, ngày Việt Nam và điều kiện ghi từ hợp đồng tới nghiệm thu', async () => {
    const { store, app, url, pid, init } = await setup();
    const [, , extra] = await init();
    const now = new Date('2026-12-21T17:05:00Z');
    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(now);
    try {
      expect((await get(app, url)).schedule.tasks.map((t: { status: string }) => t.status)).toEqual(['doing', 'doing', 'todo']);
      await store.projects.update(pid, { status: 'acceptance', progress: {
        lines: [{ index: 0, percent: 100 }, { index: 1, percent: 45 }], updatedAt: now.toISOString(), overallPct: '65.00',
      } });
      vi.setSystemTime(new Date('2026-12-24T17:05:00Z'));
      const r = await patch(app, path(extra!.id), { done: true, name: 'Đã chờ' });
      expect(r.json().schedule.tasks).toMatchObject([
        { percent: 100, status: 'done' }, { percent: 45, status: 'late' }, { status: 'done', name: 'Đã chờ' },
      ]);
      await patch(app, path(extra!.id), { done: false });
      expect((await get(app, url, KHACH)).schedule.tasks[2]).toMatchObject({ done: false, status: 'doing' });
      await store.projects.update(pid, { status: 'warranty' });
      expect((await remove(app, extra!.id)).statusCode).toBe(409);
    } finally {
      vi.useRealTimers();
    }
  });

  it('đổi thợ tính từ công lưu ở server, không công giữ ngày, gửi ngày kết thúc thì giữ ngày nhập', async () => {
    const { app, init, schedulePlan } = await setup();
    const [a, b] = await init();
    schedulePlan.mockClear();
    const r = await patch(app, path(a!.id), { workers: 4 });
    expect(r.statusCode, r.body).toBe(200);
    expect(schedulePlan.mock.calls[0]![0]).toMatchObject({ workers: 4, lines: [{ labor: [{ quantity: '6.8' }] }] });
    expect((await patch(app, path(b!.id), { workers: 3 })).json().schedule.tasks[1].end).toBe(tasks[1]!.end);
    const manual = await patch(app, path(a!.id), { workers: 6, end: start });
    expect(manual.json().schedule.tasks[0].end).toBe(start);
    expect(schedulePlan).toHaveBeenCalledTimes(1);
  });

  it('dời theo bản cũ, gồm việc nối tiếp cùng ngày, lỗi không ghi dở', async () => {
    const { app, url, init, scheduleShift } = await setup();
    const [a] = await init();
    const before = await get(app, url);
    const update = { end: '2026-12-24', shiftFollowing: true };
    scheduleShift.mockRejectedValueOnce(new AppError('UPSTREAM_ERROR', 'Lỗi tính lịch'));
    expect((await patch(app, path(a!.id), update)).statusCode).toBe(502);
    expect(await get(app, url)).toEqual(before);
    const r = await patch(app, path(a!.id), update);
    expect(scheduleShift.mock.calls[1]![0]).toMatchObject({
      changed_ref: 'line:0', new_end: update.end, tasks: [
        { end: dates.end }, { start: dates.end }, { kind: 'wait', start: '2026-12-25' },
      ],
    });
    expect(r.json().schedule.tasks).toMatchObject([
      { end: update.end }, { start: '2026-12-24', end: '2026-12-26' }, { start: '2026-12-27', end: '2026-12-28' },
    ]);
    expect(await get(app, url)).toEqual(r.json());
  });

  it('hai thay đổi chồng nhau không ghi đè âm thầm', async () => {
    const { app, url, init, store, scheduleShift } = await setup();
    const [a, b] = await init();
    let ready!: () => void;
    let release!: () => void;
    const entered = new Promise<void>((resolve) => { ready = resolve; });
    const resume = new Promise<void>((resolve) => { release = resolve; });
    scheduleShift.mockImplementationOnce(async (body) => {
      ready();
      await resume;
      return fakePython.scheduleShift(body);
    });
    const first = patch(app, path(a!.id), { end: '2026-12-24', shiftFollowing: true }).then((r) => r.statusCode);
    await entered;
    // Đợi lần hai đọc đúng revision cũ, không phụ thuộc tốc độ máy chạy PostgreSQL.
    const locate = store.schedules.locateTask;
    let located!: () => void;
    const read = new Promise<void>((resolve) => { located = resolve; });
    vi.spyOn(store.schedules, 'locateTask').mockImplementationOnce(async (id) => {
      const result = await locate(id);
      located();
      return result;
    });
    const second = patch(app, path(b!.id), { workers: 7 }).then((r) => r.statusCode);
    try {
      if (process.env.TEST_STORE !== 'postgres') expect(await second).toBe(200);
      else await read;
    } finally {
      release();
    }
    const codes = await Promise.all([first, second]);
    expect(codes.sort()).toEqual([200, 409]);
    expect((await get(app, url)).schedule.revision).toBe(2);
  });

  it.runIf(process.env.TEST_STORE === 'postgres')('Postgres rollback khi lỗi sau khi ghi các thanh', async () => {
    const { app, store, url, init } = await setup();
    const [a] = await init();
    const before = await get(app, url);
    const broken: Store = { ...store, transaction: (fn) => store.transaction(async (s) => {
      const save = s.schedules.save;
      s.schedules.save = async (...args) => { await save(...args); throw new Error('Lỗi sau ghi'); };
      return fn(s);
    }) };
    const bad = await testApp({ store: broken });
    expect((await patch(bad, path(a!.id), { end: '2026-12-24', shiftFollowing: true })).statusCode).toBe(500);
    expect(await get(app, url)).toEqual(before);
  });

  it('chỉ thêm phát sinh tăng đã duyệt một lần, đánh dấu xong bằng tay', async () => {
    const { app, url, roomId, base, init } = await setup();
    await init();
    const co = await post(app, base + '/change-orders', THO, {
      reason: 'Sơn thêm', lines: [{ changeType: 'add', roomId, surface: 'wall', work: 'paint', quantity: '5' }],
    });
    const id = co.json().id;
    const payload = { ...dates, kind: 'change_order', changeOrderId: id };
    const add = () => post(app, url + '/tasks', THO, payload);
    expect((await add()).statusCode).toBe(409);
    await post(app, '/v1/change-orders/' + id + '/send', THO);
    await post(app, '/v1/change-orders/' + id + '/approve', KHACH);
    expect((await get(app, url, KHACH)).unscheduledChangeOrders).toMatchObject([{ id }]);
    const r = await add();
    expect(r.statusCode, r.body).toBe(201);
    expect(r.json().unscheduledChangeOrders).toEqual([]);
    expect((await add()).statusCode).toBe(409);
    const task = r.json().schedule.tasks.at(-1);
    expect((await patch(app, path(task.id), { done: true })).json().schedule.tasks.at(-1).status).toBe('done');
    expect((await remove(app, task.id)).statusCode).toBe(409);
  });

  it('ảnh chỉ nhận việc tự thêm hoặc phát sinh cùng dự án, xoá việc giữ ảnh chung', async () => {
    const { app, pid, url, base, init } = await setup();
    const [line] = await init();
    const add = await post(app, url + '/tasks', THO, { ...dates, kind: 'free', name: 'Dọn dẹp' });
    const id = add.json().schedule.tasks.at(-1).id;
    const m = multipart({ kind: 'progress' }, [fakeJpeg('ảnh')]);
    const upload = await app.inject({ method: 'POST', url: base + '/photos', headers: { ...THO, ...m.headers }, payload: m.payload });
    const photoId = upload.json().items[0].id;
    const tag = (taskId: string) => app.inject({ method: 'PUT', url: base + '/progress', headers: THO,
      payload: { photoIds: [photoId], photoTags: [{ photoId, taskId, stage: 'after' }] } });
    expect((await tag(line!.id)).statusCode).toBe(400);
    expect((await tag(pid)).statusCode).toBe(400);
    expect((await tag(id)).statusCode).toBe(200);
    const photo = async () => (await get(app, base + '/progress', KHACH)).history[0].photos[0];
    expect(await photo()).toMatchObject({ id: photoId, taskId: id });
    expect((await remove(app, id)).statusCode).toBe(200);
    expect(await photo()).toMatchObject({ id: photoId, taskId: null, lineIndex: null });
    expect((await tag(id)).statusCode).toBe(400);
  });
});

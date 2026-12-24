import { randomUUID } from 'node:crypto';
import type { Deps } from '../../deps.js';
import { ownedProject, projectForUser } from '../../shared/access.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import type { Store } from '../../store/store.js';
import type { Project, Quote, Schedule, ScheduleTask, WorkSurface } from '../../store/types.js';
import { workDay } from '../payments/progress.schema.js';
import type { AddInput, CreateInput, PatchInput, PreviewInput } from './schedule.schema.js';

const invalid = (message: string) => new AppError('VALIDATION_ERROR', message);
const conflict = (message: string) => new AppError('CONFLICT', message);
const missingTask = () => new AppError('NOT_FOUND', 'Không tìm thấy việc trong lịch');
const SURFACE_VI: Partial<Record<WorkSurface, string>> = { floor: 'Sàn', wall: 'Tường', ceiling: 'Trần' };
/** F1 [10]: bề mặt đứng đầu để cột tên hẹp vẫn phân biệt được, vd. "Trần: Sơn nước · Phòng khách". */
const lineName = (line: Quote['lines'][number]) => {
  const surface = SURFACE_VI[line.surface];
  const work = line.label || line.normName || line.work;
  return [surface ? `${surface}: ${work}` : work, line.room].filter(Boolean).join(' · ');
};

/** F1 [6]: chỉ những trạng thái đang thi công mới được ghi lịch. */
async function editable(s: Store, user: AuthUser, id: string) {
  const p = await ownedProject(s, user, id);
  if (!p.contract || !['contracted', 'in_progress', 'acceptance'].includes(p.status)) {
    throw conflict('Chỉ sửa lịch từ lúc ký hợp đồng đến khi bàn giao');
  }
  return p;
}

/** F1 [6]: dùng chung khi đọc lịch và gửi mức hoàn thành cho estimator. */
function completion(p: Project, t: ScheduleTask) {
  if (t.kind !== 'line') return { done: !!t.doneAt, percent: t.doneAt ? 100 : 0 };
  const percent = p.progress?.lines.find((l) => l.index === t.lineIndex)?.percent ?? 0;
  return { done: percent === 100, percent };
}

/** F1 [6]: kết quả cho hai vai trò không chứa tài nguyên, cảnh báo hay đơn giá nội bộ. */
async function view(s: Store, p: Project, schedule?: Schedule) {
  if (!schedule) return { schedule: null };
  const today = workDay.format(new Date());
  const linked = new Set(schedule.tasks.map((t) => t.changeOrderId));
  const unscheduledChangeOrders = (await s.changeOrders.listByProject(p.id))
    .filter((c) => c.status === 'approved' && c.deltaVnd > 0 && !linked.has(c.id))
    .map(({ id, seq, reason, title, deltaVnd }) => ({ id, seq, reason, title, deltaVnd }));
  const tasks = schedule.tasks.map((t) => {
    const { done, percent } = completion(p, t);
    const status = done ? 'done' : t.end < today ? 'late' : percent > 0 || t.start <= today ? 'doing' : 'todo';
    return { ...t, percent, done, status };
  });
  return { schedule: { ...schedule, tasks }, unscheduledChangeOrders };
}

/** F1 [6]: giữ thứ tự còn hợp lệ, nối ref mới theo dòng dự toán rồi việc tự thêm. */
function reconcile(q: Quote, input: PreviewInput) {
  const refs = [...q.lines.map((_, i) => 'line:' + i), ...input.freeTasks.map((t) => 'free:' + t.id)];
  if (refs.length > 200) throw invalid('Lịch tối đa 200 việc');
  const valid = new Set(refs);
  const supplied = new Set([...(input.order ?? []), ...Object.keys(input.days ?? {}), ...Object.keys(input.workersByRef ?? {})]);
  const removedRefs = [...supplied].filter((ref) => !valid.has(ref));
  const addedRefs = input.order ? refs.filter((ref) => !input.order!.includes(ref)) : [];
  const order = input.order?.filter((ref) => valid.has(ref)).concat(addedRefs);
  return { order, removedRefs, addedRefs };
}

/** F1 [6]: lập lịch không ghi, tạo và sửa lịch không gọi luồng chuyển trạng thái dự án. */
export function scheduleService({ store, python }: Deps) {
  async function calculate(q: Quote, input: PreviewInput) {
    const { order, removedRefs, addedRefs } = reconcile(q, input);
    const estimate = await store.estimates.get(q.estimateId);
    if (!estimate || estimate.projectId !== q.projectId || estimate.result.lines.length !== q.lines.length) {
      throw conflict('Không tìm thấy dự toán khớp với báo giá');
    }
    const free = new Map(input.freeTasks.map((t) => ['free:' + t.id, t]));
    const lines = q.lines.map((line, index) => {
      const ref = 'line:' + index;
      return {
        index, norm_code: line.normCode,
        labor: (estimate.result.lines[index]!.resources ?? []).filter((r) => r.kind === 'labor'),
        days: input.days?.[ref], workers: input.workersByRef?.[ref],
      };
    });
    const result = await python.schedulePlan({
      start_date: input.startDate, workers: input.workers, work_sunday: input.workSunday, order, lines,
      free_tasks: input.freeTasks.map((t) => ({ ...t, days: input.days?.['free:' + t.id] ?? t.days })),
    });
    const indices = new Map(lines.map((l) => ['line:' + l.index, l.index]));
    const tasks = result.tasks.map(({ ref, start, end, work_days, labor_cong, basis }) => {
      const extra = free.get(ref);
      const index = indices.get(ref);
      if (index === undefined && !extra) throw new AppError('UPSTREAM_ERROR', 'Estimator trả việc lạ');
      return {
        ref, start, end, workDays: work_days, laborCong: labor_cong, basis,
        workers: input.workersByRef?.[ref] ?? input.workers,
        name: extra?.name ?? lineName(q.lines[index!]!), kind: extra?.kind ?? 'work',
      };
    });
    return { tasks, endDate: result.end_date, removedRefs, addedRefs };
  }

  /** F1 [6]: đọc lại toàn bộ thanh sau khi giữ khóa, chỉ ghi khi thao tác hoàn tất. */
  async function edit(user: AuthUser, target: { projectId: string; revision?: number },
    change: (current: Schedule, p: Project, s: Store) => Promise<ScheduleTask[]>) {
    return store.transaction(async (s) => {
      const current = await s.schedules.get(target.projectId, true);
      const p = await editable(s, user, target.projectId);
      if (!current) throw conflict('Dự án chưa tạo lịch');
      if (target.revision !== undefined && current.revision !== target.revision) {
        throw conflict('Lịch đã thay đổi, hãy tải lại');
      }
      const tasks = await change(current, p, s);
      const next = { ...current, tasks, revision: current.revision + 1 };
      const response = await view(s, p, next);
      await s.schedules.save(next, current);
      return response;
    });
  }

  async function taskProject(id: string) {
    const target = await store.schedules.locateTask(id);
    if (!target) throw missingTask();
    return target;
  }

  return {
    async preview(user: AuthUser, id: string, input: PreviewInput) {
      const q = await store.quotes.get(id);
      if (!q) throw new AppError('NOT_FOUND', 'Không tìm thấy báo giá');
      await ownedProject(store, user, q.projectId);
      if (q.status !== 'draft' && q.status !== 'approved') throw conflict('Chỉ xem lịch của báo giá nháp hoặc đã duyệt');
      return calculate(q, input);
    },

    async get(user: AuthUser, id: string) {
      const p = await projectForUser(store, user, id);
      return view(store, p, await store.schedules.get(p.id));
    },

    async create(user: AuthUser, projectId: string, input: CreateInput) {
      const project = await editable(store, user, projectId);
      if (await store.schedules.get(projectId)) throw conflict('Dự án đã có lịch');
      const quote = await store.quotes.get(project.contract!.quoteId);
      if (!quote || quote.projectId !== projectId || quote.status !== 'approved' ||
          (input.quoteId && input.quoteId !== quote.id)) throw conflict('Cần báo giá đã ký của dự án');
      const rows = new Map(input.tasks.map((t) => [t.ref, t]));
      const extra = input.tasks.filter((t) => t.ref.startsWith('free:'));
      if (quote.lines.length + extra.length !== rows.size || quote.lines.some((_, i) => !rows.has('line:' + i))) {
        throw invalid('Mỗi dòng báo giá phải có đúng một thanh');
      }
      if (extra.length > 50) throw invalid('Tối đa 50 việc tự thêm');
      // Chỉ lấy công và cơ sở tính từ server. Ngày đã kéo của thợ được giữ nguyên.
      const calculated = await calculate(quote, {
        startDate: input.tasks[0]!.start, workers: input.workers, workSunday: input.workSunday,
        freeTasks: [], days: quote.terms.schedule?.days,
        workersByRef: Object.fromEntries(input.tasks.map((t) => [t.ref, t.workers])),
      });
      const meta = new Map(calculated.tasks.map((t) => [t.ref, t]));
      const id = randomUUID();
      const createdAt = new Date().toISOString();
      const tasks = input.tasks.map((t, sort): ScheduleTask => {
        const base = { id: randomUUID(), scheduleId: id, ref: t.ref, start: t.start, end: t.end, workers: t.workers, sort, createdAt };
        if (t.ref.startsWith('free:')) return { ...base, name: t.name!, kind: 'free', dayKind: t.kind!, basis: 'manual' };
        const source = meta.get(t.ref);
        if (!source) throw new AppError('UPSTREAM_ERROR', 'Estimator trả thiếu việc');
        return { ...base, name: source.name, kind: 'line', lineIndex: Number(t.ref.slice(5)), dayKind: 'work',
          basis: source.basis, laborCong: source.laborCong ?? undefined };
      });
      const schedule = { id, projectId, quoteId: quote.id, workers: input.workers, workSunday: input.workSunday,
        createdBy: user.uid, createdAt, tasks, revision: 1 };
      return store.transaction(async (s) => {
        const p = await editable(s, user, projectId);
        const response = await view(s, p, schedule);
        await s.schedules.save(schedule);
        return response;
      });
    },

    async add(user: AuthUser, projectId: string, input: AddInput) {
      return edit(user, { projectId }, async (current, p, s) => {
        if (current.tasks.length >= 200) throw invalid('Lịch tối đa 200 việc');
        const id = randomUUID();
        const base = { id, scheduleId: current.id, start: input.start, end: input.end, workers: input.workers,
          sort: (current.tasks.at(-1)?.sort ?? -1) + 1, createdAt: new Date().toISOString(), basis: 'manual' as const };
        if (input.kind === 'free') {
          if (current.tasks.filter((t) => t.kind === 'free').length >= 50) throw invalid('Tối đa 50 việc tự thêm');
          return [...current.tasks, { ...base, ref: 'free:' + id, kind: 'free', dayKind: input.dayKind, name: input.name }];
        }
        const co = await s.changeOrders.get(input.changeOrderId);
        if (!co || co.projectId !== p.id) throw new AppError('NOT_FOUND', 'Không tìm thấy phát sinh');
        if (co.status !== 'approved' || co.deltaVnd <= 0) throw conflict('Cần phát sinh tăng đã duyệt');
        if (current.tasks.some((t) => t.changeOrderId === co.id)) throw conflict('Phát sinh đã có trong lịch');
        return [...current.tasks, { ...base, ref: 'change_order:' + co.id, kind: 'change_order', dayKind: 'work',
          changeOrderId: co.id, name: co.title || co.reason }];
      });
    },

    async patch(user: AuthUser, id: string, input: PatchInput) {
      return edit(user, await taskProject(id), async (current, p, s) => {
        const old = current.tasks.find((t) => t.id === id);
        if (!old) throw missingTask();
        if (old.kind === 'line' && (input.done !== undefined || input.name !== undefined)) {
          throw invalid('Dòng báo giá giữ tên và lấy % từ tiến độ');
        }
        const { shiftFollowing, done, ...fields } = input;
        const changed = { ...old, ...fields };
        if (done !== undefined) changed.doneAt = done ? old.doneAt ?? new Date().toISOString() : undefined;
        if (input.workers && input.workers !== old.workers && !input.end && old.lineIndex !== undefined &&
            old.laborCong && !/^0(?:\.0+)?(?:e[+-]?\d+)?$/i.test(old.laborCong)) {
          const line = (await s.quotes.get(current.quoteId))?.lines[old.lineIndex];
          if (!line) throw conflict('Không tìm thấy dòng báo giá đã ký');
          const plan = await python.schedulePlan({
            start_date: changed.start, workers: input.workers, work_sunday: current.workSunday,
            lines: [{ index: old.lineIndex, norm_code: line.normCode, labor: [{ quantity: old.laborCong, unit: 'cong' }] }],
            free_tasks: [],
          });
          changed.end = plan.end_date;
        }
        if (changed.start > changed.end) throw invalid('Ngày kết thúc phải từ ngày bắt đầu');
        const updates = new Map<string, ScheduleTask>([[id, changed]]);
        if (shiftFollowing && changed.end > old.end) {
          const originals = new Map(current.tasks.map((t) => [t.ref, t]));
          const result = await python.scheduleShift({
            changed_ref: old.ref, new_end: changed.end, work_sunday: current.workSunday,
            tasks: current.tasks.map((t) => ({ ref: t.ref, start: t.start, end: t.end, kind: t.dayKind, ...completion(p, t) })),
          });
          for (const move of result.tasks) {
            const task = originals.get(move.ref);
            if (!task || updates.has(task.id) || move.start > move.end) throw new AppError('UPSTREAM_ERROR', 'Kết quả dời lịch không hợp lệ');
            updates.set(task.id, { ...task, start: move.start, end: move.end });
          }
        }
        return current.tasks.map((t) => updates.get(t.id) ?? t);
      });
    },

    async remove(user: AuthUser, id: string) {
      return edit(user, await taskProject(id), async (current) => {
        const task = current.tasks.find((t) => t.id === id);
        if (!task) throw missingTask();
        if (task.kind !== 'free') throw conflict('Chỉ được xoá việc tự thêm');
        return current.tasks.filter((t) => t.id !== id);
      });
    },
  };
}

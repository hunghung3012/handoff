import { randomUUID } from 'node:crypto';
import type { FastifyBaseLogger } from 'fastify';
import type { z } from 'zod';
import type { Deps } from '../../deps.js';
import { ownedProject, projectForUser } from '../../shared/access.js';
import type { AuthUser } from '../../shared/auth.js';
import { assistantProgressRelay } from '../../realtime/chat-hub.js';
import { AppError } from '../../shared/errors.js';
import type {
  AssistantContent,
  AssistantConversation,
  AssistantMessage,
  AssistantStage,
  PhotoKind,
  Project,
  ProposalItem,
  RetextureImage,
  Surface,
} from '../../store/types.js';
import { catalogService } from '../catalog/catalog.service.js';
import { conditionForAI } from '../room-conditions/room-conditions.logic.js';
import { photosService } from '../photos/photos.service.js';
import type { EditBody, MessageBody, ProposalInput, RetextureBody } from './assistant.schema.js';
import { lastImage, roomRetexture, timedOut } from './retexture.js';
import { workAdapter, type WorkAdapter } from './work-adapter.js';

/** Ảnh người dùng gửi cho AI (vật liệu mẫu / phòng tham khảo). */
const CHAT_PHOTO_KINDS: PhotoKind[] = ['survey', 'measure', 'progress'];
const IMAGE_OPTIONS = ['Có, tạo ảnh', 'Không cần'];

type Snake = Record<string, unknown>;
type AssistantReply = {
  stage: AssistantStage;
  message: string;
  /** C5 [3]: nhận thêm cờ multi từ assistant (chỉ lưu vào inquiry khi true). */
  questions: { id: string; text: string; options: string[]; multi?: boolean }[];
  proposal: Snake[] | null;
  observations: string | null;
  dropped: string[];
  prompt_version: string;
  model: string;
};

/**
 * C5: trợ lý gợi ý vật liệu trong dự toán (chỉ thợ). Gateway giữ hội thoại + danh sách; services/assistant gọi LLM
 * (não thay được). Vật liệu luôn tra lại từ catalog; AI không ra số tiền (AGENTS.md luật 4), thợ duyệt (luật 5).
 */
export function assistantService(deps: Deps, log: FastifyBaseLogger) {
  const { store, python, files, chatHub } = deps;
  const catalog = catalogService(deps);
  const photos = photosService(deps);
  const rooms = roomRetexture(deps);
  const jobs = new Set<Promise<void>>();
  const writes = new Map<string, Promise<void>>();

  /** C5 [4]: tuần tự hoá ghi JSON của từng hội thoại trên gateway, không giữ lượt ghi lúc vẽ. */
  async function serial<T>(id: string, action: () => Promise<T>) {
    const previous = writes.get(id);
    let release!: () => void;
    const current = new Promise<void>((resolve) => { release = resolve; });
    writes.set(id, current);
    await previous;
    try {
      return await action();
    } finally {
      release();
      if (writes.get(id) === current) writes.delete(id);
    }
  }

  function write<A extends unknown[], T>(action: (user: AuthUser, id: string, ...args: A) => Promise<T>) {
    return (user: AuthUser, id: string, ...args: A) => serial(id, () => action(user, id, ...args));
  }

  // ------------------------------------------------------------------ bối cảnh gửi AI
  /** C2 [2.4]: dùng chung ánh xạ định mức, không giữ giá trong bộ nhớ này. */
  const adapters = new Map<string, Promise<WorkAdapter>>();
  function adapter(p: Project) {
    if (!adapters.has(p.region)) {
      adapters.set(p.region, workAdapter(python, p.region).catch((error) => {
        adapters.delete(p.region);
        throw error;
      }));
    }
    return adapters.get(p.region)!;
  }

  async function context(p: Project, mapping: WorkAdapter) {
    const ms = await store.measurements.listByProject(p.id);
    // B6: tình trạng khu vực đã xác nhận (chỉ lỗi còn tick). Khu vực chưa có → không gửi gì.
    const conds = await store.roomConditions.listByProject(p.id);
    const condPhotos = await store.roomConditionPhotos.listByProject(p.id);
    return {
      project_name: p.name,
      region: p.region,
      address: p.address,
      rooms: p.rooms.map((r) => {
        const m = ms.find((x) => x.id === r.measurementId);
        return {
          id: r.id, name: r.name, kind: r.kind,
          ...(m?.areas ? { floor_m2: m.areas.floorM2, wall_m2: m.areas.wallNetM2, ceiling_m2: m.areas.ceilingM2 } : {}),
          ...(m ? { length_m: m.lengthM, width_m: m.widthM, height_m: m.heightM } : {}),
          ...(() => {
            const c = conditionForAI(
              conds.find((x) => x.roomId === r.id),
              condPhotos.filter((x) => x.roomId === r.id),
            );
            return c ? { condition: c } : {};
          })(),
        };
      }),
      works: mapping.works,
    };
  }

  function toSnake(i: ProposalItem, names: Map<string, string>) {
    return {
      room_id: i.roomId, surface: i.surface, work: i.work, resource_id: i.resourceId,
      // Vật liệu thợ tự nhập: AI không tra được, gửi mã riêng + tên để AI biết dòng đó đã có.
      material_id: i.materialId ?? `custom:${i.contractorMaterialId}`,
      reason: i.reason ?? names.get(i.contractorMaterialId ?? '') ?? null,
      alternatives: i.alternatives ?? [],
      edited_by_user: Boolean(i.editedByUser || i.contractorMaterialId),
    };
  }

  function fromSnake(x: Snake): ProposalItem {
    const id = String(x.material_id);
    return {
      roomId: String(x.room_id), surface: x.surface as Surface, work: String(x.work), resourceId: String(x.resource_id),
      ...(id.startsWith('custom:') ? { contractorMaterialId: id.slice(7) } : { materialId: id }),
      ...(x.reason ? { reason: String(x.reason) } : {}),
      ...((x.alternatives as string[] | undefined)?.length ? { alternatives: x.alternatives as string[] } : {}),
      ...(x.edited_by_user ? { editedByUser: true } : {}),
    };
  }

  // ------------------------------------------------------------------ hiển thị
  /** Danh sách kèm thông tin vật liệu (tên, giá, nguồn) tra lại từ catalog lúc đọc: không lưu giá trong hội thoại. */
  async function proposalView(user: AuthUser, p: Project, items: ProposalItem[]) {
    if (!items.length) return [];
    const mapping = await adapter(p);
    const rooms = new Map(p.rooms.map((r) => [r.id, r.name]));
    return Promise.all(
      items.map(async (i) => ({
        ...mapping.actual(i),
        room: rooms.get(i.roomId) ?? i.roomId,
        material: await catalog.refView(p.contractorId === user.uid ? user.uid : p.contractorId, i, p.region),
        alternativeMaterials: (
          await Promise.all((i.alternatives ?? []).map((a) => catalog.refView(p.contractorId, { materialId: a }, p.region)))
        ).filter(Boolean),
      })),
    );
  }

  async function view(user: AuthUser, p: Project, c: AssistantConversation) {
    const owner = user.uid === p.contractorId;
    const visible = owner ? c.messages : c.messages.filter((m) =>
      !m.contents?.some((x) => x.type === 'retexture_setup' || x.type === 'retexture_edit_confirm'));
    const messages = await Promise.all(
      visible.map(async (m) => {
        const photo = m.photoId ? ((await photos.views([m.photoId]))[0] ?? null) : null;
        const contents = await Promise.all(
          (m.contents ?? []).map(async (x) => {
            if (x.type === 'materials') return { ...x, items: await proposalView(user, p, x.items) };
            if (x.type === 'image' || x.type === 'retexture_setup') return rooms.content(x, m, owner);
            return x;
          }),
        );
        return { ...m, photo, contents };
      }),
    );
    return { ...c, messages, proposal: await proposalView(user, p, c.proposal) };
  }

  async function load(user: AuthUser, id: string) {
    const c = await store.assistantConversations.get(id);
    if (!c) throw new AppError('NOT_FOUND', 'Không tìm thấy hội thoại');
    const p = await projectForUser(store, user, c.projectId);
    // Khách chỉ xem đề xuất thợ đã chốt.
    if (user.uid !== p.contractorId && c.status !== 'finalized') throw new AppError('NOT_FOUND', 'Không tìm thấy hội thoại');
    return { c, p };
  }

  async function owned(user: AuthUser, id: string) {
    const { c, p } = await load(user, id);
    if (p.contractorId !== user.uid) throw new AppError('FORBIDDEN', 'Chỉ thợ của dự án');
    return { c, p };
  }

  const msg = (m: Omit<AssistantMessage, 'id' | 'at'>): AssistantMessage => ({ id: randomUUID(), at: new Date().toISOString(), ...m });

  /** Kiểm danh sách thợ gửi: khu vực, công việc, vật liệu có thật và đúng tài nguyên. */
  async function checkItems(user: AuthUser, p: Project, items: ProposalInput[], prev: ProposalItem[]) {
    const mapping = await adapter(p);
    const works = mapping.works;
    const out: ProposalItem[] = [];
    for (const input of items) {
      const it = mapping.actual(input);
      const where = `${p.rooms.find((r) => r.id === it.roomId)?.name ?? it.roomId} · ${it.surface}:${it.work}`;
      if (!p.rooms.some((r) => r.id === it.roomId)) throw new AppError('NOT_FOUND', `Không có khu vực ${it.roomId}`);
      const w = works.find((x) => x.surface === it.surface && x.work === it.work);
      if (!w) throw new AppError('VALIDATION_ERROR', `${where}: công việc không có`);
      const match = mapping.resolve(it);
      if (!match) throw new AppError('VALIDATION_ERROR', `${where}: '${it.resourceId}' không thuộc công việc`);
      const m = await catalog.refView(user.uid, it, p.region);
      if (!m) throw new AppError('NOT_FOUND', `${where}: không tìm thấy vật liệu`);
      if (match.categoryId ? m.categoryId !== match.categoryId : m.resourceId !== match.representative) {
        throw new AppError('VALIDATION_ERROR', `${where}: '${String(m.name)}' không dùng cho ${it.resourceId}`);
      }
      const same = prev.map((x) => mapping.actual(x)).find((x) => x.roomId === it.roomId && x.surface === it.surface && x.work === it.work
        && x.resourceId === it.resourceId && x.materialId === it.materialId && x.contractorMaterialId === it.contractorMaterialId);
      out.push({ ...it, ...(same && !same.editedByUser ? {} : { editedByUser: true }) });
    }
    return out;
  }

  /** C5 [4]: mở luồng ảnh sau khi thợ xác nhận danh sách. */
  async function activeImage(user: AuthUser, id: string) {
    const { c, p } = await owned(user, id);
    if (c.status !== 'active' || !c.proposal.length || !['offer_image', 'done'].includes(c.stage)) {
      throw new AppError('CONFLICT', 'Cần xác nhận danh sách trong hội thoại đang mở');
    }
    return { c, p };
  }

  /** C5 [4]: nạp lại trước khi thay tin đang vẽ để không ghi đè tin mới. */
  async function render(p: Project, c: AssistantConversation, pending: AssistantMessage, image: RetextureImage) {
    const relay = assistantProgressRelay(chatHub, [p.contractorId], { scope: 'chat', conversationId: c.id }, pending.id);
    const notify = (item: RetextureImage) => relay.onEvent({
      type: 'status', key: 'retexture', messageId: pending.id, status: item.status, photoId: item.photoId,
      state: item.status === 'generating' ? 'running' : 'done',
      text: item.error ?? item.caption ?? 'Đang vẽ lại phòng…',
    });
    try {
      notify(image);
      let result: RetextureImage;
      try {
        result = await rooms.render(p, c, image, await adapter(p));
      } catch (e) {
        const error = e instanceof AppError && !e.message.includes('://') ? e.message : 'Không tạo được ảnh. Vui lòng thử lại.';
        log.warn({ messageId: pending.id, code: e instanceof AppError ? e.code : 'INTERNAL' }, 'Tạo ảnh phòng thất bại');
        result = { ...image, status: 'failed', error };
      }
      await serial(c.id, async () => {
        const current = await store.assistantConversations.get(c.id);
        if (!current || current.status !== 'active') return;
        const messages = current.messages.map((m) => m.id === pending.id
          ? { ...m, contents: [result], promptVersion: result.promptVersion } : m);
        const latest = lastImage(messages);
        // Không đổi giai đoạn nếu thợ đã chuyển sang chọn ảnh hoặc đề xuất mới trong lúc chờ.
        const later = messages.slice(messages.findIndex((m) => m.id === pending.id) + 1);
        const changed = later.some((m) => m.contents?.some((x) => x.type === 'retexture_setup' || x.type === 'materials'));
        await store.assistantConversations.update(c.id, {
          messages, ...(latest ? { imagePhotoId: latest.photoId } : {}),
          ...(result.status === 'done' && latest?.id === pending.id && !changed ? { stage: 'done' } : {}),
          updatedAt: new Date().toISOString(),
        });
        notify(result);
      });
    } finally {
      relay.done();
    }
  }

  const api = {
    async list(user: AuthUser, projectId: string) {
      const p = await projectForUser(store, user, projectId);
      const isOwner = p.contractorId === user.uid;
      const all = (await store.assistantConversations.listByProject(p.id))
        .filter((c) => isOwner || c.status === 'finalized')
        .sort((a, b) => b.createdAt.localeCompare(a.createdAt));
      return Promise.all(all.map((c) => view(user, p, c)));
    },

    async create(user: AuthUser, projectId: string, title?: string) {
      const p = await ownedProject(store, user, projectId);
      const c = await store.assistantConversations.create({
        projectId: p.id, createdBy: user.uid, ...(title ? { title } : {}), status: 'active', stage: 'gather', messages: [], proposal: [],
      });
      return view(user, p, c);
    },

    async get(user: AuthUser, id: string) {
      const { c, p } = await load(user, id);
      return view(user, p, c);
    },

    /**
     * 1 lượt: lưu tin của thợ → AI trả lời (hỏi / gợi ý / hỏi tạo ảnh) → lưu.
     * C5 [4]: trong lúc chờ, tiến trình (bước, suy nghĩ, chữ, khối sắp có) đẩy xuống socket của thợ
     * (`assistant.progress`, hết lượt `assistant.done`, cả khi lỗi); response + dữ liệu lưu y như trước.
     */
    async send(user: AuthUser, id: string, body: z.infer<typeof MessageBody>) {
      const { c, p } = await owned(user, id);
      if (c.status !== 'active') throw new AppError('CONFLICT', 'Hội thoại đã chốt, mở hội thoại mới để gợi ý lại');
      const [photoId] = body.photoId ? await photos.attach(p.id, [body.photoId], CHAT_PHOTO_KINDS) : [];
      const photo = photoId ? await store.photos.get(photoId) : undefined;
      const userMsg = msg({ role: 'user', ...(body.text ? { text: body.text } : {}), ...(photoId ? { photoId } : {}), ...(body.event ? { event: body.event } : {}) });
      const history = c.messages
        .map((m) => ({ role: m.role, text: m.text ?? (m.contents ?? []).filter((x) => x.type === 'text').map((x) => (x as { text: string }).text).join('\n') }))
        .filter((m) => m.text);

      const relay = assistantProgressRelay(chatHub, [p.contractorId], { scope: 'chat', conversationId: c.id }, randomUUID());
      const base = lastImage(c.messages);
      if (c.stage === 'done' && base && body.text) {
        try {
          const content = await rooms.classify(base, body.text, history);
          if (content.type === 'text') relay.onEvent({ type: 'blocked', message: content.text });
          const done = await store.assistantConversations.update(c.id, {
            messages: [...c.messages, userMsg, msg({ role: 'assistant', contents: [content] })],
            updatedAt: new Date().toISOString(),
          });
          return view(user, p, done);
        } finally {
          relay.done();
        }
      }
      const names = new Map<string, string>();
      for (const i of c.proposal) {
        if (i.contractorMaterialId) names.set(i.contractorMaterialId, String((await catalog.refView(user.uid, i, p.region))?.name ?? ''));
      }
      const mapping = await adapter(p);
      const r = (await python.assistantChatStream({
        context: await context(p, mapping),
        history,
        text: body.text ?? null,
        image: photo ? { url: files.originalUrl(photo, 10 * 60).url, mime: `image/${photo.format === 'jpg' ? 'jpeg' : photo.format}` } : null,
        event: body.event ?? null,
        stage: c.stage,
        proposal: mapping.proposalForAI(c.proposal).map((i) => toSnake(i, names)),
      }, relay.onEvent).catch((e: unknown) => {
        relay.done();
        throw e;
      })) as AssistantReply;

      const proposal = r.proposal ? mapping.fromProposal(r.proposal.map(fromSnake), c.proposal)
        : c.proposal.map((i) => mapping.actual(i));
      const contents: AssistantContent[] = [];
      if (r.observations) contents.push({ type: 'observation', text: r.observations });
      if (r.message) contents.push({ type: 'text', text: r.message });
      if (r.proposal) contents.push({ type: 'materials', items: proposal, dropped: r.dropped });
      const questions = r.questions
        .filter((q) => q.id !== 'image')
        .map(({ id, text, options, multi }) => ({ id, text, options, ...(multi ? { multi: true } : {}) }));
      if (questions.length) contents.push({ type: 'inquiry', questions });
      if (r.stage === 'offer_image') contents.push({ type: 'image_offer', options: IMAGE_OPTIONS });

      const done = await store.assistantConversations.update(c.id, {
        messages: [...c.messages, userMsg, msg({ role: 'assistant', contents, promptVersion: r.prompt_version, model: r.model })],
        proposal,
        stage: r.stage,
        updatedAt: new Date().toISOString(),
      });
      relay.done();
      return view(user, p, done);
    },

    /** Thợ sửa / thêm / xoá dòng (dòng đổi được đánh dấu editedByUser để AI giữ nguyên). */
    async setProposal(user: AuthUser, id: string, items: ProposalInput[]) {
      const { c, p } = await owned(user, id);
      if (c.status !== 'active') throw new AppError('CONFLICT', 'Hội thoại đã chốt');
      const proposal = await checkItems(user, p, items, c.proposal);
      const done = await store.assistantConversations.update(c.id, {
        proposal,
        stage: c.stage === 'gather' && proposal.length ? 'review' : c.stage,
        updatedAt: new Date().toISOString(),
      });
      return view(user, p, done);
    },

    /** C5 [4]: chọn ảnh và tuỳ chọn trước khi vẽ. */
    async image(user: AuthUser, id: string) {
      const { c, p } = await activeImage(user, id);
      const done = await store.assistantConversations.update(c.id, {
        stage: 'offer_image',
        messages: [
          ...c.messages,
          msg({ role: 'user', event: 'image_requested', text: IMAGE_OPTIONS[0] }),
          msg({ role: 'assistant', contents: [await rooms.setup(p, c)] }),
        ],
        updatedAt: new Date().toISOString(),
      });
      return view(user, p, done);
    },

    /** C5 [4]: lưu kết quả theo ảnh để còn đối chiếu khi thợ đổi lựa chọn. */
    async inspect(user: AuthUser, id: string, photoId: string) {
      const { c, p } = await activeImage(user, id);
      const setup = await rooms.inspect(p, c, photoId);
      const done = await store.assistantConversations.update(id, {
        messages: [...c.messages, msg({ role: 'assistant', contents: [setup] })], updatedAt: new Date().toISOString(),
      });
      return view(user, p, done);
    },

    /** C5 [4]: lưu tin generating trước, việc gọi dịch vụ ảnh nằm ngoài request. */
    async retexture(user: AuthUser, id: string, body: z.infer<typeof RetextureBody> | z.infer<typeof EditBody>) {
      const { c, p } = await activeImage(user, id);
      const image = await rooms.prepare(p, c, body);
      const pending = msg({ role: 'assistant', contents: [image] });
      const done = await store.assistantConversations.update(id, { messages: [...c.messages, pending], updatedAt: pending.at });
      const job = render(p, c, pending, image)
        .catch((error: unknown) => log.error({ err: error, messageId: pending.id }, 'Không lưu được kết quả tạo ảnh'))
        .finally(() => jobs.delete(job));
      jobs.add(job);
      return view(user, p, done);
    },

    /** Thợ chốt: khách của dự án xem được danh sách + ảnh (chỉ đọc). */
    async finalize(user: AuthUser, id: string) {
      const { c, p } = await owned(user, id);
      if (c.status === 'finalized') return view(user, p, c);
      if (c.messages.some((m) => !timedOut(m) && m.contents?.some((x) => x.type === 'image' && x.status === 'generating'))) {
        throw new AppError('CONFLICT', 'Vui lòng chờ tạo ảnh xong trước khi chốt');
      }
      if (!c.proposal.length) throw new AppError('CONFLICT', 'Chưa có vật liệu nào để chốt');
      const mapping = await adapter(p);
      const done = await store.assistantConversations.update(c.id, {
        proposal: c.proposal.map((i) => mapping.actual(i)),
        status: 'finalized', finalizedAt: new Date().toISOString(), updatedAt: new Date().toISOString(),
      });
      return view(user, p, done);
    },
  };
  return {
    ...api, jobs, send: write(api.send), setProposal: write(api.setProposal), image: write(api.image),
    inspect: write(api.inspect), retexture: write(api.retexture), finalize: write(api.finalize),
  };
}

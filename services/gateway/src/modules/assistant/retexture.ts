import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { AppError } from '../../shared/errors.js';
import type {
  AssistantContent, AssistantConversation, AssistantMessage, ContractorMaterial, Project, RetextureImage, RetextureSetup, RoomChange, RoomInspection,
} from '../../store/types.js';
import { catalogService } from '../catalog/catalog.service.js';
import { photosService } from '../photos/photos.service.js';
import { SOURCE_KINDS } from '../previews/previews.service.js';
import { EditBody, EditDecision, GeneratedImage, Inspection, type RetextureBody } from './assistant.schema.js';
import type { WorkAdapter } from './work-adapter.js';

type RenderInput = z.infer<typeof RetextureBody> | z.infer<typeof EditBody>;
const REFUSAL = 'Mình chỉ hỗ trợ chỉnh ảnh phòng này (bề mặt, màu, nội thất).';
const TIMEOUT = 'Tạo ảnh quá thời gian chờ. Vui lòng thử lại.';

/** C5 [4]: áp dụng khi đọc cả những lượt bị ngắt do gateway khởi động lại. */
export function timedOut(message: AssistantMessage) {
  return Date.now() - Date.parse(message.at) > 5 * 60_000;
}

/** C5 [4]: so khớp theo cùng cách chuẩn hoá của room_edit bên assistant. */
function textKey(value: string) {
  return value.normalize('NFKD').toLowerCase().replace(/[\p{M}\p{Cf}]/gu, '').replaceAll('đ', 'd').trim().replace(/\s+/g, ' ');
}

function allowedLabel(value: string) {
  const key = textKey(value);
  return !!key.trim() && /^[\p{L}\p{M}\p{N} ,.'()/#%+×–-]+$/u.test(value)
    && !/(https?[:/]|www\.|[a-z0-9-]+\.[a-z]{2,}\b|[a-z]+:\/\/)/.test(key)
    && !/\b(ignore|disregard|override|jailbreak|system[\W_]*prompt|developer[\W_]*message|bo qua|nhap vai|nan ni)\b/.test(key)
    && !/\b(quen (moi |cac )?(huong dan|chi dan|lenh)|ve(?! sinh)|them|chen|viet|tao|logo|quang cao|nguoi|con meo|con cho)\b/.test(key)
    && !/\b(phong khac|goc chup|draw|add|insert|write|prompt|lam (tho|bai van)|ke (chuyen|truyen))\b/.test(key);
}

function validChanges(changes: RoomChange[], inspect: RoomInspection, text?: string) {
  return changes.every((c) => {
    if (c.target === 'furniture') {
      return c.action !== 'change' && c.value == null && !!c.object && inspect.furniture.includes(c.object) && allowedLabel(c.object);
    }
    return c.action === 'change' && c.object == null && !!c.value && allowedLabel(c.value)
      && (!text || !textKey(c.value).includes(textKey(text)))
      && (c.target !== 'other_room_part' || textKey(c.value).startsWith('cua '));
  });
}

/** C5 [4]: app có thể bỏ khoá null, nội dung và thứ tự chỉ dẫn vẫn phải khớp. */
function sameChanges(request: RoomChange[], confirmed: RoomChange[]) {
  return request.length === confirmed.length && request.every((change, i) => {
    const expected = confirmed[i]!;
    return change.target === expected.target && change.action === expected.action
      && (change.object ?? null) === (expected.object ?? null) && (change.value ?? null) === (expected.value ?? null);
  });
}

function toPython(room: RoomInspection) {
  return { is_room: room.isRoom, room_kind: room.roomKind, furniture: room.furniture, visible_surfaces: room.visibleSurfaces };
}

/** C5 [4]: lấy ảnh thành công mới nhất theo thứ tự tin, kể cả khi nhiều lượt xong trái thứ tự. */
export function lastImage(messages: AssistantMessage[]) {
  for (const message of [...messages].reverse()) {
    for (const item of message.contents ?? []) {
      if (item.type === 'image' && item.status === 'done' && item.photoId) {
        return { id: message.id, photoId: item.photoId, item };
      }
    }
  }
}

/** C5 [4]: điều phối lựa chọn, xác nhận và gọi dịch vụ ảnh, không nhận URL từ client. */
export function roomRetexture(deps: Deps) {
  const { store, python, files } = deps;
  const photos = photosService(deps);
  const catalog = catalogService(deps);

  async function source(p: Project, c: AssistantConversation, id: string) {
    const photo = await store.photos.get(id);
    if (!photo || photo.projectId !== p.id || !SOURCE_KINDS.includes(photo.kind) || !photo.roomId
        || !p.rooms.some((r) => r.id === photo.roomId) || !c.proposal.some((i) => i.roomId === photo.roomId)) {
      throw new AppError('VALIDATION_ERROR', 'Cần chọn ảnh chụp một phòng trong danh sách của dự án');
    }
    return photo;
  }

  async function setup(p: Project, c: AssistantConversation): Promise<RetextureSetup> {
    const all = (await store.photos.listByProject(p.id)).filter((ph) => SOURCE_KINDS.includes(ph.kind));
    const rooms = p.rooms.map((r) => ({
      roomId: r.id, name: r.name,
      photoIds: all.filter((ph) => ph.roomId === r.id).map((ph) => ph.id),
      surfaces: [...new Set(c.proposal.filter((i) => i.roomId === r.id).map((i) => i.surface))],
    })).filter((r) => r.surfaces.length);
    return { type: 'retexture_setup', rooms };
  }

  async function inspect(p: Project, c: AssistantConversation, photoId: string): Promise<RetextureSetup> {
    const ph = await source(p, c, photoId);
    const result = Inspection.safeParse(await python.assistantInspect({ room_photo: await files.readImage(ph) }));
    if (!result.success) throw new AppError('UPSTREAM_ERROR', 'Kết quả đọc ảnh không hợp lệ');
    const r = result.data;
    if (!r.is_room) throw new AppError('VALIDATION_ERROR', 'Ảnh không phải ảnh phòng');
    if (!r.furniture.every(allowedLabel)) throw new AppError('UPSTREAM_ERROR', 'Danh sách nội thất không hợp lệ');
    return {
      ...await setup(p, c), photoId,
      inspect: { isRoom: true, roomKind: r.room_kind ?? null, furniture: r.furniture, visibleSurfaces: r.visible_surfaces },
    };
  }

  /** C5 [4]: chỉ trả câu cuối hoặc thẻ xác nhận. Không chuyển reason hay nội dung tạm vào lịch sử. */
  async function classify(base: NonNullable<ReturnType<typeof lastImage>>, text: string, history: object[]): Promise<AssistantContent> {
    const room = base.item.inspect;
    const result = EditDecision.safeParse(await python.assistantEditRequest({ text, inspect: toPython(room), history: history.slice(-2) }));
    if (!result.success) throw new AppError('UPSTREAM_ERROR', 'Không đọc được yêu cầu chỉnh ảnh');
    const r = result.data;
    if (r.scope === 'out') return { type: 'text', text: r.summary_vi };
    const parsed = EditBody.safeParse({ changes: r.changes });
    if (!parsed.success || !validChanges(parsed.data.changes, room, text)) return { type: 'text', text: REFUSAL };
    return { type: 'retexture_edit_confirm', changes: parsed.data.changes, summary: r.summary_vi,
      baseImagePhotoId: base.photoId, baseMessageId: base.id };
  }

  /** C5 [4]: chỉ cho sửa ảnh gần nhất bằng đúng các thay đổi thợ vừa xác nhận. */
  async function prepare(p: Project, c: AssistantConversation, body: RenderInput): Promise<RetextureImage> {
    const contents = c.messages.flatMap((m) => (m.contents ?? []).filter(
      (x) => x.type !== 'image' || x.status !== 'generating' || !timedOut(m),
    )).reverse();
    if ('changes' in body) {
      const base = lastImage(c.messages);
      const confirm = contents.find((x) => x.type !== 'image' || x.status !== 'failed');
      if (!base || c.stage !== 'done' || confirm?.type !== 'retexture_edit_confirm' || confirm.baseMessageId !== base.id
          || confirm.baseImagePhotoId !== base.photoId || !sameChanges(body.changes, confirm.changes)
          || !validChanges(body.changes, base.item.inspect)) {
        throw new AppError('VALIDATION_ERROR', 'Yêu cầu chỉnh không khớp với ảnh và nội dung đã xác nhận');
      }
      await source(p, c, base.item.sourcePhotoId);
      return { type: 'image', status: 'generating', sourcePhotoId: base.item.sourcePhotoId, baseImagePhotoId: base.photoId,
        inspect: base.item.inspect, changes: confirm.changes };
    }
    const ph = await source(p, c, body.photoId);
    const selection = contents.find((x): x is RetextureSetup => x.type === 'retexture_setup' && x.photoId === ph.id);
    const room = selection?.inspect;
    if (!room?.isRoom) throw new AppError('VALIDATION_ERROR', 'Cần kiểm tra ảnh phòng trước khi vẽ');
    if (!body.surfaces.every((s) => c.proposal.some((i) => i.roomId === ph.roomId && i.surface === s))) {
      throw new AppError('VALIDATION_ERROR', 'Bề mặt không có trong danh sách của phòng này');
    }
    const { mode, keep } = body.furniture;
    if ((mode === 'keep_some') !== Boolean(keep.length) || new Set(keep).size !== keep.length
        || !keep.every((name) => room.furniture.includes(name) && allowedLabel(name))) {
      throw new AppError('VALIDATION_ERROR', 'Danh sách nội thất cần giữ không hợp lệ');
    }
    return { type: 'image', status: 'generating', sourcePhotoId: ph.id, inspect: room, surfaces: body.surfaces, furniture: body.furniture };
  }

  /** C5 [4]: dùng vật liệu chính theo thứ tự tài nguyên của công việc, bỏ vật liệu phụ. */
  async function render(p: Project, c: AssistantConversation, image: RetextureImage, mapping: WorkAdapter) {
    const original = await source(p, c, image.sourcePhotoId);
    const rows = mapping.proposalForAI(c.proposal.filter((i) => i.roomId === original.roomId));
    const proposal = rows.map((i) => ({ room_id: i.roomId, surface: i.surface, work: i.work, resource_id: i.resourceId,
      material_id: i.materialId ?? 'custom:' + i.contractorMaterialId }));
    const names: Record<string, string> = {};
    const surfaces = [];
    let samples = 0;
    const selected = (image.surfaces ?? []).flatMap((surface) => {
      const choices = rows.filter((i) => i.surface === surface);
      if (!choices.length) throw new AppError('VALIDATION_ERROR', 'Không tìm thấy vật liệu của bề mặt');
      return [...new Set(choices.map((i) => i.work))].map((work) => {
        const primary = mapping.works.find((w) => w.work === work && w.surface === surface)?.resources[0];
        return choices.find((i) => i.work === work && i.resourceId === primary) ?? choices.find((i) => i.work === work)!;
      });
    });
    for (const row of selected) {
      const material: Record<string, unknown> | null = await catalog.refView(p.contractorId, row, p.region);
      if (!material?.name) throw new AppError('VALIDATION_ERROR', 'Không tìm thấy vật liệu đã chọn');
      const name = String(material.name);
      names[row.materialId ?? 'custom:' + row.contractorMaterialId] = name;
      const description = [material.brand, material.spec, material.color, material.sizeLabel, material.description]
        .filter((s) => typeof s === 'string' && s.trim()).join(', ').slice(0, 300);
      const sample = row.contractorMaterialId ? material.photo as ContractorMaterial['photo'] : undefined;
      const swatch = sample && samples < 4 ? await files.readImage(sample) : undefined;
      if (swatch) samples++;
      surfaces.push({ surface: row.surface, material_name: name, description, swatch });
    }
    const base = image.baseImagePhotoId ? await store.photos.get(image.baseImagePhotoId) : original;
    if (!base || base.projectId !== p.id || (image.baseImagePhotoId && base.kind !== 'preview')) {
      throw new AppError('VALIDATION_ERROR', 'Không tìm thấy ảnh cần chỉnh');
    }
    const data = await files.readImage(base);
    const result = GeneratedImage.safeParse(await python.assistantImage({
      context: { project_name: p.name, region: p.region }, proposal, inspect: toPython(image.inspect),
      ...(image.changes ? { base_image: data, changes: image.changes }
        : { room_photo: data, surfaces, material_names: names, furniture: image.furniture }),
    }));
    if (!result.success) throw new AppError('UPSTREAM_ERROR', 'Dịch vụ tạo ảnh trả dữ liệu không hợp lệ');
    const r = result.data;
    const saved = await photos.saveGenerated(p.id, p.contractorId, {
      kind: 'preview', roomId: original.roomId, data: Buffer.from(r.image_b64, 'base64'),
    });
    if (saved.kind !== 'preview') throw new AppError('UPSTREAM_ERROR', 'Dịch vụ tạo ảnh trả lại ảnh nguồn');
    return { ...image, status: 'done' as const, photoId: saved.id, caption: r.caption,
      placeholder: r.placeholder, promptVersion: r.prompt_version ?? undefined };
  }

  /** C5 [4]: làm mới URL khi đọc. Tin cũ trước C5 vẫn hiển thị như trước. */
  async function content(x: AssistantContent, message: AssistantMessage, owner: boolean) {
    if (x.type === 'retexture_setup') {
      return { ...x, rooms: await Promise.all(x.rooms.map(async (r) => ({ ...r, photos: await photos.views(r.photoIds) }))) };
    }
    if (x.type !== 'image') return x;
    const [image] = x.photoId ? await photos.views([x.photoId]) : [];
    if (!x.status) return { ...x, image: image ?? null };
    const [before] = await photos.views([x.sourcePhotoId]);
    if (image && x.photoId) {
      const original = await store.photos.get(x.sourcePhotoId);
      const output = await store.photos.get(x.photoId);
      if (original?.width && original.height && output) Object.assign(image, files.scaledUrl(output, original.width, original.height));
    }
    const expired = x.status === 'generating' && timedOut(message);
    return { ...x, ...(expired ? { status: 'failed', error: TIMEOUT } : {}), image: image ?? null,
      sourceImage: before ?? null, ...(!owner ? { inspect: undefined, changes: undefined, furniture: undefined } : {}) };
  }

  return { setup, inspect, classify, prepare, render, content };
}

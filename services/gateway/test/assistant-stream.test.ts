import { afterEach, describe, expect, it, vi } from 'vitest';
import type { AssistantStreamEvent } from '../src/clients/python.js';
import { createPythonServices } from '../src/clients/python.js';
import { loadConfig } from '../src/config.js';
import { assistantProgressRelay, createMemoryChatHub, type ChatEvent } from '../src/realtime/chat-hub.js';
import { AppError } from '../src/shared/errors.js';
import { KHACH, THO, fakePython, post, setupEstimate, testApp } from './helpers.js';

type App = Awaited<ReturnType<typeof testApp>>;

/** Trả NDJSON chia thành các mảnh tuỳ ý (mô phỏng mạng cắt giữa dòng / giữa ký tự UTF-8). */
function ndjson(pieces: (string | Uint8Array)[], status = 200) {
  return (async () => {
    const enc = new TextEncoder();
    const stream = new ReadableStream<Uint8Array>({
      start(c) {
        for (const p of pieces) c.enqueue(typeof p === 'string' ? enc.encode(p) : p);
        c.close();
      },
    });
    return new Response(stream, { status, headers: { 'content-type': 'application/x-ndjson' } });
  }) as unknown as typeof fetch;
}

describe('C5 [4]: đọc NDJSON từ assistant', () => {
  it('ghép dòng bị cắt giữa chừng (cả giữa ký tự UTF-8), trả response của final', async () => {
    const lines = [
      { type: 'status', key: 'read', text: 'Đang đọc yêu cầu', state: 'running' },
      { type: 'text', delta: 'Gạch vân đá' },
      { type: 'final', response: { stage: 'gather', message: 'Gạch vân đá' } },
    ].map((x) => JSON.stringify(x) + '\n').join('');
    const bytes = new TextEncoder().encode(lines);
    const cut = bytes.indexOf(0xc3) + 1; // giữa chữ "ạ" (2 byte)
    const py = createPythonServices(loadConfig({}), ndjson([bytes.slice(0, 5), bytes.slice(5, cut), bytes.slice(cut)]));
    const seen: AssistantStreamEvent[] = [];
    const r = await py.assistantChatStream({}, (e) => seen.push(e));
    expect(r).toEqual({ stage: 'gather', message: 'Gạch vân đá' });
    expect(seen.map((e) => e.type)).toEqual(['status', 'text']);
    expect(seen[1]!.delta).toBe('Gạch vân đá');
  });

  it('error → AppError như call(): 503 → UPSTREAM_ERROR giữ thông điệp, 422 → VALIDATION_ERROR', async () => {
    const err = (status: number) => ndjson([
      JSON.stringify({ type: 'text', delta: 'x' }) + '\n',
      JSON.stringify({ type: 'error', status, message: 'Trợ lý AI tạm thời không trả lời được: quá tải' }) + '\n',
    ]);
    const e = (await createPythonServices(loadConfig({}), err(503)).assistantChatStream({}, () => {}).catch((x) => x)) as AppError;
    expect(e).toMatchObject({ code: 'UPSTREAM_ERROR', message: 'Trợ lý AI tạm thời không trả lời được: quá tải' });
    expect(e.details).toEqual({ status: 503, path: '/chat/stream' });
    await expect(createPythonServices(loadConfig({}), err(422)).assistantChatStream({}, () => {})).rejects.toMatchObject({ code: 'VALIDATION_ERROR' });
  });

  it('lỗi HTTP trước luồng (401 / 503 JSON) như call(); hết luồng không có final → UPSTREAM_ERROR', async () => {
    const json = (async () => new Response(JSON.stringify({ detail: 'invalid internal key' }), { status: 401 })) as unknown as typeof fetch;
    await expect(createPythonServices(loadConfig({}), json).assistantChatStream({}, () => {}))
      .rejects.toMatchObject({ code: 'UPSTREAM_ERROR', message: 'invalid internal key' });
    const cut = ndjson([JSON.stringify({ type: 'text', delta: 'x' }) + '\n']);
    await expect(createPythonServices(loadConfig({}), cut).assistantChatStream({}, () => {}))
      .rejects.toMatchObject({ code: 'UPSTREAM_ERROR', message: '/chat/stream kết thúc mà không có kết quả' });
  });

  it('gửi X-Internal-Key tới /chat/stream', async () => {
    let url = '';
    let headers: Headers | undefined;
    const f = (async (u: string, init?: RequestInit) => {
      url = u;
      headers = new Headers(init?.headers);
      return ndjson([JSON.stringify({ type: 'final', response: {} })])(u, init);
    }) as unknown as typeof fetch;
    await createPythonServices(loadConfig({ INTERNAL_KEY: 'k' }), f).assistantChatStream({}, () => {});
    expect(url).toMatch(/\/chat\/stream$/);
    expect(headers?.get('x-internal-key')).toBe('k');
  });
});

describe('C5 [4]: chuyển tiến trình xuống WebSocket', () => {
  afterEach(() => {
    vi.useRealTimers();
  });

  it('gom text / thinking 100 ms, giữ thứ tự với sự kiện khác, seq tăng dần', () => {
    vi.useFakeTimers();
    const hub = createMemoryChatHub();
    const got: ChatEvent[] = [];
    hub.attach('u1', (e) => got.push(e));
    const relay = assistantProgressRelay(hub, ['u1'], { scope: 'chat', conversationId: 'c1' }, 't1');
    relay.onEvent({ type: 'thinking', delta: 'a' });
    relay.onEvent({ type: 'thinking', delta: 'b' });
    expect(got).toHaveLength(0);
    vi.advanceTimersByTime(100);
    relay.onEvent({ type: 'text', delta: 'X' });
    relay.onEvent({ type: 'text', delta: 'Y' });
    relay.onEvent({ type: 'pending', block: 'materials', text: '…' });
    relay.onEvent({ type: 'text', delta: 'Z' });
    relay.done();
    expect(got.map((e) => (e.type === 'assistant.progress' ? [e.seq, e.event.type, e.event.delta ?? e.event.block] : [e.type])))
      .toEqual([[1, 'thinking', 'ab'], [2, 'text', 'XY'], [3, 'pending', 'materials'], [4, 'text', 'Z'], ['assistant.done']]);
    expect(got.every((e) => 'scope' in e && e.scope === 'chat' && e.conversationId === 'c1' && e.turnId === 't1')).toBe(true);
  });
});

async function connect(app: App, headers: Record<string, string>) {
  const { ticket } = (await app.inject({ method: 'POST', url: '/v1/chats/ws-ticket', headers })).json();
  const ws = await app.injectWS(`/v1/chats/ws?ticket=${ticket}`);
  const events: ChatEvent[] = [];
  ws.on('message', (d: Buffer) => events.push(JSON.parse(d.toString())));
  return { ws, events };
}

async function waitFor<T>(fn: () => T | undefined, ms = 1000): Promise<T> {
  const end = Date.now() + ms;
  for (;;) {
    const v = fn();
    if (v) return v;
    if (Date.now() > end) throw new Error('hết giờ chờ sự kiện');
    await new Promise((r) => setTimeout(r, 10));
  }
}

describe('C6 [3]: chuyển blocked từ NDJSON qua WebSocket và lưu câu từ chối', () => {
  it.each([
    { scope: 'chat', message: 'Mình chỉ hỗ trợ gợi ý vật liệu hoàn thiện cho dự án này.' },
    { scope: 'import', message: 'Mình chỉ hỗ trợ về vật liệu và nhập bảng giá vật liệu.' },
  ])('$scope: xả chữ tạm, gửi riêng blocked trước done, chỉ lưu lời từ chối', async ({ scope, message }) => {
    const chat = scope === 'chat';
    const response = {
      message, questions: [], dropped: [], prompt_version: 'test', model: 'fake',
      ...(chat ? { stage: 'gather', proposal: null } : { scope: 'out', ready: false, mappings: [], patches: [], excluded: [] }),
    };
    const lines = [
      { type: 'thinking', delta: 'Suy nghĩ tạm' },
      { type: 'text', delta: 'Bản ' },
      { type: 'text', delta: 'nháp' },
      { type: 'blocked', message },
      { type: 'final', response },
    ].map((e) => JSON.stringify(e) + '\n').join('');
    const py = createPythonServices(loadConfig({}), ndjson([lines]));
    const app = await testApp({ python: {
      assistantChatStream: py.assistantChatStream,
      assistantMaterialImportStream: py.assistantMaterialImportStream,
    } });
    const tho = await connect(app, THO);
    try {
      const base = chat ? '/v1/assistant/conversations' : '/v1/me/materials/imports';
      const create = chat ? `/v1/projects/${(await setupEstimate(app)).project.id}/assistant/conversations` : base;
      const { id } = (await post(app, create, THO)).json();
      const url = `${base}/${id}`;
      const sent = await post(app, `${url}/messages`, THO, { text: 'Kể chuyện cười' });
      expect(sent.statusCode).toBe(200);
      const done = await waitFor(() => tho.events.find((e) => e.type === 'assistant.done'));
      const target = { scope, turnId: done.turnId, ...(chat ? { conversationId: id } : { importId: id }) };
      expect(tho.events.filter((e) => e.type.startsWith('assistant.'))).toEqual([
        { ...target, type: 'assistant.progress', seq: 1, event: { type: 'thinking', delta: 'Suy nghĩ tạm' } },
        { ...target, type: 'assistant.progress', seq: 2, event: { type: 'text', delta: 'Bản nháp' } },
        { ...target, type: 'assistant.progress', seq: 3, event: { type: 'blocked', message } },
        { ...target, type: 'assistant.done' },
      ]);

      const saved = (await app.inject({ url, headers: THO })).json();
      expect(saved.messages).toMatchObject([{ role: 'user', text: 'Kể chuyện cười' }, { role: 'assistant' }]);
      expect(JSON.stringify(saved.messages)).not.toMatch(/Suy nghĩ tạm|Bản nháp/);
      if (chat) {
        expect(saved.messages[1].contents).toEqual([{ type: 'text', text: message }]);
        expect(saved.proposal).toEqual([]);
      } else {
        expect(saved.messages[1]).toEqual({ role: 'assistant', text: message, at: expect.any(String) });
        expect(saved.rows).toEqual([]);
      }
    } finally {
      tho.ws.terminate();
      await app.close();
    }
  });
});

describe('C5 [4]: gửi tin trợ lý phát tiến trình cho thợ', () => {
  it('thợ nhận progress đúng thứ tự rồi done; khách không nhận; dữ liệu lưu như luồng không stream', async () => {
    const app = await testApp();
    const { project, roomId } = await setupEstimate(app);
    const tho = await connect(app, THO);
    const khach = await connect(app, KHACH);
    const id = (await post(app, `/v1/projects/${project.id}/assistant/conversations`, THO)).json().id;
    const r = await post(app, `/v1/assistant/conversations/${id}/messages`, THO, { text: 'Trung bình, gợi ý giúp' });
    expect(r.statusCode).toBe(200);
    await waitFor(() => tho.events.find((e) => e.type === 'assistant.done'));
    const mine = tho.events.filter((e) => e.type.startsWith('assistant.'));
    const progress = mine.filter((e) => e.type === 'assistant.progress');
    expect(progress.map((e) => e.event.type)).toEqual(['status', 'thinking', 'status', 'text', 'pending']);
    expect(progress.find((e) => e.event.type === 'thinking')?.event.delta).toBe('Cần tra gạch.');
    expect(progress.map((e) => e.seq)).toEqual([1, 2, 3, 4, 5]);
    expect(mine.at(-1)).toMatchObject({ type: 'assistant.done', scope: 'chat', conversationId: id });
    expect(new Set(mine.map((e) => (e as { turnId: string }).turnId)).size).toBe(1);
    expect(khach.events.filter((e) => e.type.startsWith('assistant.'))).toEqual([]);

    // Cùng đầu vào qua luồng cũ (assistantChat) → cùng hội thoại lưu (trừ id / giờ).
    const old = await testApp({ python: { assistantChatStream: (body) => fakePython.assistantChat(body) } });
    const o = await setupEstimate(old);
    const oid = (await post(old, `/v1/projects/${o.project.id}/assistant/conversations`, THO)).json().id;
    const or = await post(old, `/v1/assistant/conversations/${oid}/messages`, THO, { text: 'Trung bình, gợi ý giúp' });
    const strip = (c: { stage: string; messages: { role: string; contents?: unknown }[]; proposal: unknown[] }, room: string) =>
      JSON.stringify({ stage: c.stage, contents: c.messages.map((m) => [m.role, m.contents]), proposal: c.proposal }).replaceAll(room, 'ROOM');
    expect(strip(r.json(), roomId)).toEqual(strip(or.json(), o.roomId));
    tho.ws.terminate();
    khach.ws.terminate();
    await app.close();
    await old.close();
  });

  it('lỗi giữa chừng → vẫn phát assistant.done, POST trả lỗi như cũ, không lưu lượt', async () => {
    const app = await testApp({
      python: {
        assistantChatStream: async (_b, onEvent) => {
          onEvent({ type: 'text', delta: 'Đang' });
          throw new AppError('UPSTREAM_ERROR', 'Trợ lý AI tạm thời không trả lời được: quá tải', { status: 503, path: '/chat/stream' });
        },
      },
    });
    const { project } = await setupEstimate(app);
    const tho = await connect(app, THO);
    const id = (await post(app, `/v1/projects/${project.id}/assistant/conversations`, THO)).json().id;
    const r = await post(app, `/v1/assistant/conversations/${id}/messages`, THO, { text: 'hi' });
    expect(r.statusCode).toBe(502);
    expect(r.json().error.message).toContain('quá tải');
    const done = await waitFor(() => tho.events.find((e) => e.type === 'assistant.done'));
    expect(done).toMatchObject({ conversationId: id });
    expect(tho.events.filter((e) => e.type === 'assistant.progress').map((e) => e.event)).toEqual([{ type: 'text', delta: 'Đang' }]);
    expect((await app.inject({ url: `/v1/assistant/conversations/${id}`, headers: THO })).json().messages).toEqual([]);
    tho.ws.terminate();
    await app.close();
  });
});

/** multipart tay như material-imports.test.ts: fakePython đọc nội dung file như JSON mô tả bảng. */
function uploadAi(app: App, content: object) {
  const b = '----handofftest';
  const body = Buffer.concat([
    Buffer.from(`--${b}\r\nContent-Disposition: form-data; name="mode"\r\n\r\nai\r\n`),
    Buffer.from(`--${b}\r\nContent-Disposition: form-data; name="file"; filename="bao-gia.xlsx"\r\nContent-Type: application/octet-stream\r\n\r\n`),
    Buffer.from(JSON.stringify(content)),
    Buffer.from(`\r\n--${b}--\r\n`),
  ]);
  return app.inject({ method: 'POST', url: '/v1/me/materials/imports', headers: { ...THO, 'content-type': `multipart/form-data; boundary=${b}` }, payload: body });
}

describe('C5 [8]: nhập vật liệu qua AI phát tiến trình scope import', () => {
  it('lượt đầu + lượt sau: progress (có bước "Đang kiểm giá") rồi done, đúng importId; người khác không nhận', async () => {
    const app = await testApp();
    const tho = await connect(app, THO);
    const other = await connect(app, { 'x-dev-user': 'tho2:contractor' });
    const doc = { sheets: [{ name: 'BG', rows: [['Tên hàng', 'Đơn giá'], ['Gạch vân gỗ', '185.000']] }] };
    const s = (await uploadAi(app, doc)).json();
    expect(s.mode).toBe('ai');
    await waitFor(() => tho.events.find((e) => e.type === 'assistant.done'));
    const first = tho.events.filter((e) => e.type.startsWith('assistant.'));
    expect(first.every((e) => 'scope' in e && e.scope === 'import' && e.importId === s.id)).toBe(true);
    const evs = first.filter((e) => e.type === 'assistant.progress').map((e) => [e.event.type, e.event.key ?? e.event.block, e.event.state]);
    expect(evs).toEqual([
      ['status', 'read', 'running'], ['pending', 'import_table', undefined], ['status', 'read', 'done'],
      ['status', 'apply', 'running'], ['status', 'apply', 'done'],
    ]);
    tho.events.length = 0;
    const r = await app.inject({ method: 'POST', url: `/v1/me/materials/imports/${s.id}/messages`, headers: THO, payload: { text: 'ok' } });
    expect(r.statusCode).toBe(200);
    await waitFor(() => tho.events.find((e) => e.type === 'assistant.done'));
    expect(other.events.filter((e) => e.type.startsWith('assistant.'))).toEqual([]);
    tho.ws.terminate();
    other.ws.terminate();
    await app.close();
  });
});

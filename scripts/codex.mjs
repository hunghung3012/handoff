// Giao việc cho Codex qua `codex app-server` để cuộc trò chuyện hiện trong app Codex (`codex exec` bị app ẩn).
// Cách dùng và quy ước: docs/ai-handoff/README.md, mục "Claude giao việc cho Codex".
//
//   node scripts/codex.mjs start --name "C6 [1] tên việc" [--write] "nội dung"
//   node scripts/codex.mjs send <threadId> [--write] "nội dung"
//   node scripts/codex.mjs list
//
// Nội dung dài: thay bằng `-` rồi đưa qua stdin.
// Mặc định chỉ đọc. --write: được sửa file trong thư mục Codex. --dir <đường dẫn>: cho ghi thêm 1 thư mục (lặp lại được).
import { spawn } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { createInterface } from 'node:readline';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';

const USAGE = 'Dùng: codex.mjs start --name <tên> [--write] <nội dung> | send <threadId> [--write] <nội dung> | list';
// Thư mục cố định cho mọi cuộc Claude ↔ Codex: `handoff-codex`, nằm cạnh thư mục chứa script này.
const FIXED_DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..', 'handoff-codex');

const { values: opt, positionals } = parseArgs({
  allowPositionals: true,
  options: {
    name: { type: 'string' },
    model: { type: 'string' },
    // hung chốt 22/12/2026: cuộc Codex làm việc với Claude (code, review) mặc định suy nghĩ high.
    effort: { type: 'string', default: 'high' },
    write: { type: 'boolean', default: false },
    dir: { type: 'string', multiple: true, default: [] },
    network: { type: 'boolean', default: false },
    minutes: { type: 'string', default: '30' },
  },
});
const [mode, ...rest] = positionals;

function fail(message) {
  console.error(message);
  process.exit(2);
}

const threadArg = mode === 'send' ? rest.shift() : undefined;
let text = rest.join(' ');
if (text === '-') text = readFileSync(0, 'utf8');
if (!['start', 'send', 'list'].includes(mode)) fail(USAGE);
if (mode !== 'list' && !text.trim()) fail(USAGE);
if (mode === 'start' && !opt.name) fail('Thiếu --name: đặt tên để dễ tìm cuộc trong app Codex.');
if (!existsSync(FIXED_DIR)) fail(`Chưa có thư mục ${FIXED_DIR}. Cách tạo: docs/ai-handoff/README.md`);
const minutes = Number(opt.minutes);
if (!(minutes > 0)) fail('--minutes phải là số dương.');
const extraDirs = opt.dir.map((d) => resolve(d));
for (const d of extraDirs) if (!existsSync(d)) fail(`Không có thư mục ${d}`);
if ((extraDirs.length || opt.network) && !opt.write) fail('--dir và --network chỉ dùng cùng --write.');

const sandboxPolicy = opt.write
  ? {
      type: 'workspaceWrite',
      writableRoots: [FIXED_DIR, ...extraDirs],
      networkAccess: opt.network,
      excludeTmpdirEnvVar: false,
      excludeSlashTmp: false,
    }
  : { type: 'readOnly', networkAccess: false };

// Trên Windows `codex` là file .cmd nên phải chạy qua shell; lệnh là hằng số, không ghép dữ liệu ngoài vào.
const server = spawn('codex app-server', { shell: true, stdio: ['pipe', 'pipe', 'inherit'] });
const pending = new Map();
let nextId = 0;
let finishTurn;
let failTurn;
const turnFinished = new Promise((ok, no) => {
  finishTurn = ok;
  failTurn = no;
});
turnFinished.catch(() => {}); // lỗi được xử lý ở chỗ await; tránh unhandledRejection khi lỗi đến sớm
let usage;

const write = (message) => server.stdin.write(`${JSON.stringify(message)}\n`);
function call(method, params) {
  return new Promise((ok, no) => {
    const id = ++nextId;
    pending.set(id, { ok, no });
    write({ id, method, params });
  });
}

function onItem(item) {
  if (item.type === 'agentMessage') console.log(`\n${item.text}`);
  if (item.type === 'fileChange') console.log(`[sửa file: ${item.status}] ${item.changes.map((c) => c.path).join(', ')}`);
  if (item.type === 'commandExecution' && item.exitCode !== 0) {
    console.log(`[lệnh lỗi ${item.exitCode ?? item.status}] ${item.command.slice(0, 200)}`);
  }
}

createInterface({ input: server.stdout }).on('line', (line) => {
  let m;
  try {
    m = JSON.parse(line);
  } catch {
    console.error(`[app-server] ${line}`);
    return;
  }
  if (m.method && m.id !== undefined) {
    // Không tự duyệt gì ở đây: cần thêm thư mục thì chạy lại với --dir.
    console.log(`[Codex xin quyền, đã từ chối] ${m.method}`);
    write({ id: m.id, error: { code: -32601, message: 'Client không duyệt quyền; hãy báo cần thư mục nào.' } });
  } else if (m.id !== undefined) {
    const p = pending.get(m.id);
    pending.delete(m.id);
    if (m.error) p?.no(new Error(m.error.message));
    else p?.ok(m.result);
  } else if (m.method === 'item/completed') onItem(m.params.item);
  else if (m.method === 'thread/tokenUsage/updated') usage = m.params.tokenUsage.total;
  else if (m.method === 'turn/completed') finishTurn(m.params.turn);
});
const onServerGone = (error) => {
  for (const p of pending.values()) p.no(error);
  failTurn(error);
};
server.on('error', onServerGone);
server.on('exit', (code) => onServerGone(new Error(`codex app-server đã thoát (mã ${code})`)));

let threadId = threadArg;
let turnId;
const timer = setTimeout(async () => {
  console.error(`Quá ${minutes} phút, dừng lượt này. Cuộc: ${threadId}`);
  if (turnId) await Promise.race([call('turn/interrupt', { threadId, turnId }).catch(() => {}), new Promise((r) => setTimeout(r, 5000))]);
  server.stdin.end();
  process.exit(1);
}, minutes * 60_000);

try {
  await call('initialize', { clientInfo: { name: 'claude_handoff', title: 'Claude', version: '1.0.0' }, capabilities: null });
  write({ method: 'initialized' });
  if (mode === 'list') {
    const { data } = await call('thread/list', { cwd: FIXED_DIR, limit: 30 });
    for (const t of data) console.log(`${t.id}  ${t.name ?? t.preview?.slice(0, 60) ?? ''}`);
  } else {
    const common = { cwd: FIXED_DIR, approvalPolicy: 'never', sandbox: opt.write ? 'workspace-write' : 'read-only' };
    // Cuộc mới mặc định GPT-6.3-Astra; nhắn tiếp thì giữ model của cuộc, trừ khi có --model.
    const opened =
      mode === 'start'
        ? await call('thread/start', { ...common, model: opt.model ?? 'gpt-6.3-astra' })
        : await call('thread/resume', { ...common, threadId, model: opt.model });
    threadId = opened.thread.id;
    console.log(`Cuộc: ${threadId} · model: ${opened.model} · quyền: ${opt.write ? 'sửa file' : 'chỉ đọc'}`);
    const started = await call('turn/start', {
      threadId,
      input: [{ type: 'text', text, text_elements: [] }],
      sandboxPolicy,
      effort: opt.effort,
    });
    turnId = started.turn.id;
    if (mode === 'start') await call('thread/name/set', { threadId, name: opt.name });
    const turn = await turnFinished;
    if (usage) console.log(`\n[token cả cuộc] vào ${usage.inputTokens} (cache ${usage.cachedInputTokens}) · ra ${usage.outputTokens}`);
    if (turn.status !== 'completed') throw new Error(`Lượt kết thúc: ${turn.status} ${turn.error?.message ?? ''}`);
  }
} catch (error) {
  console.error(`Lỗi: ${error.message}`);
  process.exitCode = 1;
} finally {
  clearTimeout(timer);
  server.stdin.end();
}

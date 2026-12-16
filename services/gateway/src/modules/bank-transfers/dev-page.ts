/**
 * G4: trang web thử chuyển khoản VietQR (chỉ bật ở dev, GET /dev/bank-transfers).
 * Không phải giao diện thật của app: để test backend trước khi làm màn Flutter.
 * Gọi API bằng đăng nhập ảo X-Dev-User (vai contractor).
 */
export const DEV_PAGE_HTML = /* html */ `<!doctype html>
<html lang="vi">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Thử chuyển khoản VietQR · Handoff</title>
<style>
  :root {
    --bg: #f4f6f8; --card: #fff; --line: #e3e7ec; --text: #1c2530; --muted: #66727f;
    --brand: #0f766e; --brand-soft: #e6f4f2; --warn: #b45309; --warn-soft: #fef3e2;
    --bad: #b91c1c; --bad-soft: #fde8e8; --ok: #15803d; --ok-soft: #e7f6ec; --info: #1d4ed8; --info-soft: #e8effd;
  }
  * { box-sizing: border-box; }
  body { margin: 0; font: 14px/1.5 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; background: var(--bg); color: var(--text); }
  header { background: var(--card); border-bottom: 1px solid var(--line); padding: 14px 24px; display: flex; gap: 16px; align-items: center; flex-wrap: wrap; }
  header h1 { font-size: 17px; margin: 0 12px 0 0; }
  .chip { display: inline-flex; gap: 6px; align-items: center; padding: 3px 10px; border-radius: 999px; background: var(--bg); color: var(--muted); font-size: 12.5px; }
  .chip b { color: var(--text); font-weight: 600; }
  .chip.ok { background: var(--ok-soft); color: var(--ok); } .chip.bad { background: var(--bad-soft); color: var(--bad); }
  header .who { margin-left: auto; display: flex; gap: 6px; align-items: center; color: var(--muted); font-size: 12.5px; }
  header .who input { width: 220px; }
  main { display: grid; grid-template-columns: 340px 1fr; gap: 20px; padding: 20px 24px; max-width: 1280px; margin: 0 auto; }
  @media (max-width: 900px) { main { grid-template-columns: 1fr; } }
  .card { background: var(--card); border: 1px solid var(--line); border-radius: 12px; padding: 16px; }
  .card + .card { margin-top: 16px; }
  h2 { font-size: 14px; margin: 0 0 12px; }
  label { display: block; font-size: 12.5px; color: var(--muted); margin: 10px 0 4px; }
  input { width: 100%; padding: 8px 10px; border: 1px solid var(--line); border-radius: 8px; font: inherit; color: var(--text); background: #fff; }
  input:focus { outline: 2px solid var(--brand-soft); border-color: var(--brand); }
  button { font: inherit; border: 1px solid var(--line); background: #fff; color: var(--text); padding: 8px 12px; border-radius: 8px; cursor: pointer; }
  button:hover { background: var(--bg); }
  button.primary { background: var(--brand); border-color: var(--brand); color: #fff; font-weight: 600; }
  button.primary:hover { filter: brightness(1.05); }
  button.danger { color: var(--bad); }
  button:disabled { opacity: .5; cursor: not-allowed; }
  .row { display: flex; gap: 8px; flex-wrap: wrap; align-items: center; }
  .list { display: flex; flex-direction: column; gap: 6px; max-height: 420px; overflow: auto; }
  .item { border: 1px solid var(--line); border-radius: 10px; padding: 9px 11px; cursor: pointer; display: grid; grid-template-columns: 1fr auto; gap: 2px 8px; }
  .item:hover { border-color: var(--brand); }
  .item.sel { border-color: var(--brand); background: var(--brand-soft); }
  .item .code { font-family: ui-monospace, Consolas, monospace; font-weight: 600; }
  .item .sub { grid-column: 1 / -1; color: var(--muted); font-size: 12.5px; }
  .pill { display: inline-block; padding: 2px 9px; border-radius: 999px; font-size: 12px; font-weight: 600; white-space: nowrap; }
  .pending { background: var(--info-soft); color: var(--info); } .partial { background: var(--warn-soft); color: var(--warn); }
  .paid { background: var(--ok-soft); color: var(--ok); }
  .cancelled { background: var(--bg); color: var(--muted); }
  .matched { background: var(--ok-soft); color: var(--ok); } .unmatched { background: var(--warn-soft); color: var(--warn); } .ignored { background: var(--bg); color: var(--muted); }
  .pay { display: grid; grid-template-columns: minmax(180px, 240px) minmax(0, 1fr); gap: 22px; }
  @media (max-width: 1100px) { .pay { grid-template-columns: 1fr; } }
  .qr { border: 1px solid var(--line); border-radius: 12px; padding: 10px; background: #fff; text-align: center; max-width: 280px; }
  .qr svg { width: 100%; height: auto; display: block; }
  .qr .hint { font-size: 12px; color: var(--muted); margin-top: 6px; }
  .kv { display: grid; grid-template-columns: 112px minmax(0, 1fr) auto; gap: 8px 10px; align-items: center; }
  .kv .k { color: var(--muted); font-size: 12.5px; }
  .kv .v { font-weight: 600; overflow-wrap: anywhere; }
  .mono { font-family: ui-monospace, Consolas, monospace; }
  .amount { font-size: 26px; font-weight: 700; letter-spacing: -.01em; }
  .copy { padding: 3px 9px; font-size: 12px; }
  .bar { height: 8px; background: var(--bg); border-radius: 999px; overflow: hidden; margin: 6px 0 4px; }
  .bar > div { height: 100%; background: var(--brand); transition: width .4s; }
  .bar.over > div { background: var(--warn); }
  .muted { color: var(--muted); }
  .empty { color: var(--muted); text-align: center; padding: 28px 0; }
  table { width: 100%; border-collapse: collapse; font-size: 13px; }
  th, td { text-align: left; padding: 7px 8px; border-bottom: 1px solid var(--line); vertical-align: top; }
  th { color: var(--muted); font-weight: 500; font-size: 12px; }
  td.num, th.num { text-align: right; white-space: nowrap; }
  .sim { background: #fbfcfd; border: 1px dashed #c9d2dc; }
  .sim .row > button { flex: 1 1 auto; }
  #toast { position: fixed; bottom: 20px; left: 50%; transform: translateX(-50%); background: #1c2530; color: #fff; padding: 9px 16px; border-radius: 10px; opacity: 0; transition: opacity .2s; pointer-events: none; max-width: 90vw; }
  #toast.show { opacity: 1; } #toast.err { background: var(--bad); }
  .qr.done svg { opacity: .25; filter: grayscale(1); }
  .over-box { margin-top: 14px; padding: 10px 12px; border-radius: 10px; background: var(--warn-soft); color: var(--warn); font-size: 13px; }
  .over-box input { color: var(--text); }
  pre.raw { margin: 4px 0 0; padding: 8px 10px; background: #0f172a; color: #e2e8f0; border-radius: 8px; font-size: 11.5px; overflow: auto; max-height: 220px; }
  .note { font-size: 12px; color: var(--muted); margin-top: 8px; }
</style>
</head>
<body>
<header>
  <h1>Thử chuyển khoản VietQR</h1>
  <span class="chip" id="c-account">Tài khoản nhận: …</span>
  <span class="chip" id="c-webhook">Webhook SePay: …</span>
  <span class="chip" id="c-prefix">Mã: …</span>
  <span class="chip" id="c-live">○ Đang nối…</span>
  <span class="who">Đăng nhập ảo <input id="who" value="thu-chuyen-khoan:contractor" title="X-Dev-User: uid:role"></span>
</header>
<main>
  <div>
    <div class="card">
      <h2>Thợ tạo yêu cầu thanh toán</h2>
      <form id="f-create">
        <label for="amount">Số tiền (đồng)</label>
        <input id="amount" inputmode="numeric" placeholder="vd. 2.000" required>
        <label for="desc">Nội dung yêu cầu</label>
        <input id="desc" maxlength="200" placeholder="vd. Đợt 2: xong phần sơn phòng khách" required>
        <div class="row" style="margin-top:12px"><button class="primary" type="submit">Tạo yêu cầu + mã QR</button></div>
      </form>
    </div>
    <div class="card">
      <div class="row" style="justify-content:space-between"><h2 style="margin:0">Yêu cầu đã tạo</h2><button class="copy" id="b-reload">Tải lại</button></div>
      <div class="list" id="requests" style="margin-top:10px"><div class="empty">Chưa có yêu cầu</div></div>
    </div>
  </div>

  <div>
    <div class="card" id="detail"><div class="empty">Tạo hoặc chọn một yêu cầu để xem mã QR</div></div>

    <div class="card sim" id="sim" hidden>
      <h2>Giả lập ngân hàng (không cần tiền thật)</h2>
      <div class="muted" style="font-size:12.5px">Đi đúng đường của webhook SePay: ghi giao dịch, tìm mã trong nội dung, đối soát số tiền.</div>
      <div class="row" style="margin-top:6px">
        <div style="flex:1 1 140px"><label for="s-amount">Số tiền chuyển</label><input id="s-amount" inputmode="numeric"></div>
        <div style="flex:2 1 220px"><label for="s-content">Nội dung khách gõ</label><input id="s-content"></div>
      </div>
      <div class="row" style="margin-top:12px">
        <button class="primary" id="s-send">Chuyển khoản</button>
        <button id="s-exact">Đúng số còn thiếu</button>
        <button id="s-half">Chỉ chuyển một nửa</button>
        <button id="s-over">Chuyển dư 50.000</button>
        <button id="s-wrong">Gõ sai mã</button>
        <button id="s-dup" disabled title="Gửi lại đúng giao dịch vừa rồi">Webhook gửi lại (trùng)</button>
      </div>
      <div class="note" id="s-result"></div>
    </div>

    <div class="card" id="txs" hidden>
      <h2>Giao dịch của yêu cầu này</h2>
      <div id="tx-table"></div>
    </div>

    <div class="card">
      <div class="row" style="justify-content:space-between"><h2 style="margin:0">Tiền vào chưa khớp mã</h2><span class="muted" style="font-size:12.5px">Khách gõ sai / thiếu mã → thợ gán tay</span></div>
      <div id="unmatched" style="margin-top:10px"><div class="empty">Không có</div></div>
    </div>
  </div>
</main>
<div id="toast"></div>
<script>
const $ = (id) => document.getElementById(id);
const vnd = (n) => new Intl.NumberFormat('vi-VN').format(n) + ' đ';
const time = (iso) => new Date(iso).toLocaleString('vi-VN', { hour12: false });
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const STATUS = { pending: 'Chờ thanh toán', partial: 'Trả một phần', paid: 'Đã thanh toán', cancelled: 'Đã huỷ' };
const OVER = { open: 'Chưa xử lý', refunded: 'Đã hoàn cho khách', credited: 'Trừ vào lần sau' };
const MATCH = { matched: 'Đã khớp', unmatched: 'Chưa khớp', ignored: 'Bỏ qua' };
const parseAmount = (s) => Number(String(s).replace(/[^0-9]/g, ''));
let selected = null, lastSim = null, cfg = null;

function toast(msg, err) {
  const t = $('toast'); t.textContent = msg; t.className = 'show' + (err ? ' err' : '');
  clearTimeout(toast.t); toast.t = setTimeout(() => (t.className = ''), 2600);
}

async function api(path, opts = {}) {
  const res = await fetch(path, {
    ...opts,
    headers: { 'x-dev-user': $('who').value.trim(), ...(opts.body ? { 'content-type': 'application/json' } : {}) },
  });
  const text = await res.text();
  const body = res.headers.get('content-type')?.includes('json') ? JSON.parse(text || '{}') : text;
  if (!res.ok) throw new Error(body?.error?.message || body?.message || ('Lỗi ' + res.status));
  return body;
}

async function loadConfig() {
  try {
    cfg = await api('/v1/bank-transfers/config');
    const a = cfg.account;
    $('c-account').className = 'chip ' + (a ? 'ok' : 'bad');
    $('c-account').innerHTML = a ? 'Tài khoản nhận: <b>' + esc(a.bankName || a.bin) + ' · ' + esc(a.accountNo) + ' · ' + esc(a.accountName) + '</b>' : 'Chưa cấu hình tài khoản nhận (VIETQR_* trong .env)';
    $('c-webhook').className = 'chip ' + (cfg.webhook.configured ? 'ok' : 'bad');
    $('c-webhook').innerHTML = 'Webhook SePay: <b>' + (cfg.webhook.auth === 'hmac' ? 'HMAC' : 'API Key') + (cfg.webhook.configured ? ' ✓' : ' chưa có key') + '</b> <span class="mono">' + esc(cfg.webhook.path) + '</span>';
    $('c-prefix').innerHTML = 'Tiền tố mã: <b class="mono">' + esc(cfg.codePrefix) + '</b>';
  } catch (e) { toast(e.message, true); }
}

async function loadList() {
  const { items } = await api('/v1/bank-transfers');
  $('requests').innerHTML = items.length ? items.map((r) =>
    '<div class="item' + (r.id === selected ? ' sel' : '') + '" data-id="' + r.id + '">' +
    '<span class="code">' + esc(r.code) + '</span><span class="pill ' + r.status + '">' + STATUS[r.status] + '</span>' +
    '<span class="sub">' + vnd(r.amountVnd) + ' · ' + esc(r.description) +
    (r.overVnd ? ' · <b style="color:var(--warn)">thừa ' + vnd(r.overVnd) + ' (' + OVER[r.overpayment?.status || 'open'] + ')</b>' : '') + '</span></div>').join('') : '<div class="empty">Chưa có yêu cầu</div>';
  document.querySelectorAll('#requests .item').forEach((el) => (el.onclick = () => select(el.dataset.id)));
}

async function loadUnmatched() {
  const { items } = await api('/v1/bank-transfers/unmatched');
  $('unmatched').innerHTML = items.length ? '<table><tr><th>Lúc</th><th>Nội dung</th><th class="num">Số tiền</th><th>Lý do</th><th></th></tr>' + items.map((t) =>
    '<tr><td>' + time(t.transactionAt) + '</td><td class="mono">' + esc(t.content) + '</td><td class="num">' + vnd(t.amountVnd) + '</td><td class="muted">' + esc(t.note) + '</td>' +
    '<td>' + (selected ? '<button class="copy" data-tx="' + t.id + '">Gán vào yêu cầu đang chọn</button>' : '') + '</td></tr>').join('') + '</table>' : '<div class="empty">Không có</div>';
  document.querySelectorAll('#unmatched [data-tx]').forEach((b) => (b.onclick = async () => {
    try { await api('/v1/bank-transactions/' + b.dataset.tx + '/assign', { method: 'POST', body: JSON.stringify({ requestId: selected }) }); toast('Đã gán giao dịch'); refresh(); }
    catch (e) { toast(e.message, true); }
  }));
}

function renderDetail(r, svg) {
  const pct = Math.min(100, Math.round((r.receivedVnd / r.amountVnd) * 100));
  const copy = (v) => '<button class="copy" data-copy="' + esc(v) + '">Chép</button>';
  const partial = r.status === 'partial';
  const showQr = r.status === 'pending' || partial;
  const op = r.overpayment;
  $('detail').innerHTML =
    '<div class="row" style="justify-content:space-between;margin-bottom:12px"><h2 style="margin:0">' + (partial ? 'Khách quét mã để trả bù phần còn thiếu' : showQr ? 'Khách quét mã để thanh toán' : 'Chi tiết thanh toán') + '</h2>' +
    '<span class="pill ' + r.status + '">' + STATUS[r.status] + '</span></div>' +
    '<div class="pay"><div class="qr' + (showQr ? '' : ' done') + '">' + svg +
    '<div class="hint">' + (partial ? 'QR mới, chỉ đúng <b>' + vnd(r.qrAmountVnd) + '</b> còn thiếu, cùng nội dung.' : showQr ? 'Quét bằng app ngân hàng bất kỳ. Số tiền và nội dung đã điền sẵn.' : 'Đã nhận đủ, không cần quét nữa.') + '</div></div>' +
    '<div><div class="muted" style="font-size:12.5px">Số tiền yêu cầu</div><div class="amount">' + vnd(r.amountVnd) + '</div>' +
    '<div class="bar' + (r.overVnd ? ' over' : '') + '"><div style="width:' + pct + '%"></div></div>' +
    '<div class="muted" style="font-size:12.5px">Đã nhận ' + vnd(r.receivedVnd) + (r.remainingVnd ? ' · còn thiếu <b style="color:var(--warn)">' + vnd(r.remainingVnd) + '</b>' : '') + (r.overVnd ? ' · thừa <b style="color:var(--warn)">' + vnd(r.overVnd) + '</b>' : '') + '</div>' +
    '<div class="kv" style="margin-top:16px">' +
    '<span class="k">Ngân hàng</span><span class="v">' + esc(r.bank.bankName || ('BIN ' + r.bank.bin)) + '</span><span></span>' +
    '<span class="k">Số tài khoản</span><span class="v mono">' + esc(r.bank.accountNo) + '</span>' + copy(r.bank.accountNo) +
    '<span class="k">Chủ tài khoản</span><span class="v">' + esc(r.bank.accountName) + '</span><span></span>' +
    '<span class="k">Nội dung chuyển</span><span class="v mono" style="color:var(--brand)">' + esc(r.code) + '</span>' + copy(r.code) +
    '<span class="k">Yêu cầu</span><span class="v" style="font-weight:400">' + esc(r.description) + '</span><span></span>' +
    '<span class="k">Tạo lúc</span><span class="v" style="font-weight:400">' + time(r.createdAt) + '</span><span></span>' +
    (r.paidAt ? '<span class="k">Đủ tiền lúc</span><span class="v" style="font-weight:400">' + time(r.paidAt) + '</span><span></span>' : '') +
    '</div>' +
    (op ? '<div class="over-box"><b>Chuyển thừa ' + vnd(r.overVnd) + '</b> · ' + OVER[op.status] + (op.note ? ' · ' + esc(op.note) : '') +
      (op.status === 'open' ? '<div class="row" style="margin-top:8px"><input id="o-note" placeholder="Ghi chú (vd. đã hoàn tiền mặt)" style="flex:1 1 200px">' +
        '<button id="o-refund">Đã hoàn cho khách</button><button id="o-credit">Trừ vào lần sau</button></div>' : '') + '</div>' : '') +
    '<div class="row" style="margin-top:14px">' + (r.status === 'paid' ? '<button class="primary" id="b-receipt">Tải biên nhận PDF</button>' : '') +
    (r.status === 'pending' ? '<button class="danger" id="b-cancel">Huỷ yêu cầu</button>' : '') +
    '<button class="copy" data-copy="' + esc(r.qrPayload) + '">Chép chuỗi VietQR</button></div></div></div>';
  document.querySelectorAll('[data-copy]').forEach((b) => (b.onclick = () => navigator.clipboard.writeText(b.dataset.copy).then(() => toast('Đã chép'))));
  if ($('b-cancel')) $('b-cancel').onclick = async () => {
    if (!confirm('Huỷ yêu cầu ' + r.code + '? Tiền chuyển sau đó sẽ vào mục "chưa khớp".')) return;
    try { await api('/v1/bank-transfers/' + r.id + '/cancel', { method: 'POST', body: '{}' }); } catch (e) { toast(e.message, true); }
  };
  if ($('b-receipt')) $('b-receipt').onclick = async () => {
    try {
      const res = await fetch('/v1/bank-transfers/' + r.id + '/receipt.pdf', { headers: { 'x-dev-user': $('who').value.trim() } });
      if (!res.ok) throw new Error((await res.json()).error?.message || ('Lỗi ' + res.status));
      const url = URL.createObjectURL(await res.blob());
      const a = document.createElement('a'); a.href = url; a.download = 'bien-nhan-' + r.code + '.pdf'; a.click();
      setTimeout(() => URL.revokeObjectURL(url), 10000);
    } catch (e) { toast(e.message, true); }
  };
  const resolve = (action) => async () => {
    try { await api('/v1/bank-transfers/' + r.id + '/overpayment', { method: 'POST', body: JSON.stringify({ action, note: $('o-note').value || undefined }) }); toast('Đã ghi sổ tiền thừa'); }
    catch (e) { toast(e.message, true); }
  };
  if ($('o-refund')) { $('o-refund').onclick = resolve('refunded'); $('o-credit').onclick = resolve('credited'); }
}

function renderTxs(txs) {
  $('tx-table').innerHTML = txs.length ? '<table><tr><th>Giờ ngân hàng</th><th>Ngân hàng</th><th>Nội dung</th><th class="num">Số tiền</th><th>Mã GD</th><th></th></tr>' + txs.map((t) =>
    '<tr><td>' + time(t.transactionAt) + '</td><td>' + esc(t.gateway) + '</td><td class="mono">' + esc(t.content) + '</td><td class="num">' + vnd(t.amountVnd) + '</td>' +
    '<td class="mono muted">' + esc(t.referenceCode || '–') + '<br><span style="font-size:11px">' + esc(t.provider) + ' #' + esc(t.providerTxId.slice(0, 12)) + '</span></td>' +
    '<td><span class="pill ' + t.match + '">' + MATCH[t.match] + '</span></td></tr>' +
    '<tr><td colspan="6" style="border-top:0;padding-top:0"><details><summary class="muted" style="font-size:12px;cursor:pointer">Dữ liệu gốc ' + (t.provider === 'sepay' ? 'SePay' : 'giả lập') + ' gửi về</summary><pre class="raw">' + esc(JSON.stringify(t.raw, null, 2)) + '</pre></details></td></tr>').join('') + '</table>'
    : '<div class="empty">Chưa có giao dịch nào. Quét QR bằng app ngân hàng thật, hoặc dùng giả lập ở trên.</div>';
}

let lastKey = '', refreshing = null, again = false;
/** Gom các lần gọi dồn dập (nhiều sự kiện liền nhau) thành tối đa 1 lần đang chạy + 1 lần chờ. */
async function refresh() {
  if (refreshing) { again = true; return refreshing; }
  refreshing = (async () => {
    try {
      await loadList();
      await loadUnmatched();
      if (!selected) return;
      const { request: r, transactions } = await api('/v1/bank-transfers/' + selected);
      const key = r.id + r.status + r.receivedVnd + transactions.length + (r.overpayment?.status || '');
      if (key !== lastKey) {
        if (lastKey && lastKey.startsWith(r.id) && r.status === 'paid' && !lastKey.includes('paid')) toast('Đã nhận đủ tiền, tự xác nhận ✓');
        lastKey = key;
        const svg = await api('/v1/bank-transfers/' + r.id + '/qr.svg');
        renderDetail(r, svg);
        renderTxs(transactions);
        $('sim').hidden = r.status === 'cancelled'; $('txs').hidden = false;
        $('s-amount').value = new Intl.NumberFormat('vi-VN').format(r.remainingVnd || r.amountVnd);
        $('s-content').value = r.code + ' thanh toan';
      }
    } catch (e) { toast(e.message, true); }
  })();
  await refreshing;
  refreshing = null;
  if (again) { again = false; return refresh(); }
}

function select(id) { selected = id; lastKey = ''; refresh(); }

/**
 * SSE: server đẩy sự kiện khi tiền vào / đổi trạng thái → tải lại đúng lúc, không hỏi lại định kỳ.
 * Dùng fetch đọc luồng (EventSource không gửi được header đăng nhập). Rớt mạng → tự nối lại sau 3 giây.
 */
let stream = null;
async function listen() {
  stream?.abort();
  const ctl = new AbortController(); stream = ctl;
  const live = (on, text) => { $('c-live').className = 'chip ' + (on ? 'ok' : 'bad'); $('c-live').innerHTML = text; };
  try {
    const res = await fetch('/v1/bank-transfers/events', { headers: { 'x-dev-user': $('who').value.trim() }, signal: ctl.signal });
    if (!res.ok || !res.body) throw new Error('SSE ' + res.status);
    live(true, '● Trực tiếp (SSE)');
    const reader = res.body.pipeThrough(new TextDecoderStream()).getReader();
    let buf = '';
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      buf += value;
      let i;
      while ((i = buf.indexOf('\\n\\n')) >= 0) {
        const block = buf.slice(0, i); buf = buf.slice(i + 2);
        const ev = /^event: (.+)$/m.exec(block)?.[1];
        const data = /^data: (.+)$/m.exec(block)?.[1];
        if (ev === 'transfer' && data) { $('c-live').title = data; refresh(); }
      }
    }
    throw new Error('đóng');
  } catch (e) {
    if (ctl.signal.aborted) return;
    live(false, '○ Mất kết nối, nối lại…');
    setTimeout(listen, 3000);
  }
}

async function simulate(amount, content, providerTxId) {
  try {
    const r = await api('/v1/dev/bank-transfers/simulate', { method: 'POST', body: JSON.stringify({ amountVnd: amount, content, ...(providerTxId ? { providerTxId } : {}) }) });
    lastSim = { amount, content, providerTxId: r.tx.providerTxId };
    $('s-dup').disabled = false;
    $('s-result').textContent = r.duplicate ? 'Giao dịch ' + r.tx.providerTxId.slice(0, 8) + '… đã xử lý trước đó → bỏ qua, không cộng tiền lần nữa (idempotency).'
      : (r.tx.match === 'matched' ? 'Khớp mã ' + r.tx.code + ' → ' + STATUS[r.request.status] + (r.request.overVnd ? ', thừa ' + vnd(r.request.overVnd) : '') + '.' : 'Không khớp: ' + (r.tx.note || '') + '.');
  } catch (e) { toast(e.message, true); }
}

$('f-create').onsubmit = async (ev) => {
  ev.preventDefault();
  try {
    const r = await api('/v1/bank-transfers', { method: 'POST', body: JSON.stringify({ amountVnd: parseAmount($('amount').value), description: $('desc').value }) });
    toast('Đã tạo ' + r.code); select(r.id);
  } catch (e) { toast(e.message, true); }
};
$('amount').oninput = (e) => { const n = parseAmount(e.target.value); e.target.value = n ? new Intl.NumberFormat('vi-VN').format(n) : ''; };
$('s-amount').oninput = $('amount').oninput;
$('s-send').onclick = () => simulate(parseAmount($('s-amount').value), $('s-content').value);
$('s-exact').onclick = async () => { const { request: r } = await api('/v1/bank-transfers/' + selected); simulate(r.remainingVnd || r.amountVnd, r.code + ' thanh toan'); };
$('s-half').onclick = async () => { const { request: r } = await api('/v1/bank-transfers/' + selected); simulate(Math.max(1, Math.floor(r.amountVnd / 2)), r.code); };
$('s-over').onclick = async () => { const { request: r } = await api('/v1/bank-transfers/' + selected); simulate((r.remainingVnd || r.amountVnd) + 50000, r.code); };
$('s-wrong').onclick = async () => { const { request: r } = await api('/v1/bank-transfers/' + selected); simulate(r.amountVnd, 'chuyen tien sua nha'); };
$('s-dup').onclick = () => lastSim && simulate(lastSim.amount, lastSim.content, lastSim.providerTxId);
$('b-reload').onclick = refresh;
$('who').onchange = () => { selected = null; loadConfig(); refresh(); listen(); };

loadConfig(); refresh(); listen();
</script>
</body>
</html>`;

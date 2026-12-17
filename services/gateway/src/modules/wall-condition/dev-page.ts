/**
 * B6: trang web thử model đánh giá tình trạng tường (chỉ bật ở dev, GET /dev/wall-condition).
 * Không phải giao diện thật của app: để thử model trên ảnh thật trước khi gắn vào dự án / màn Flutter.
 * Gọi POST /v1/wall-condition/assess bằng đăng nhập ảo X-Dev-User (vai contractor).
 */
export const DEV_PAGE_HTML = /* html */ `<!doctype html>
<html lang="vi">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Thử đánh giá tình trạng tường · Handoff</title>
<style>
  :root {
    --bg: #f4f6f8; --card: #fff; --line: #e3e7ec; --text: #1c2530; --muted: #66727f;
    --brand: #0f766e; --brand-soft: #e6f4f2; --warn: #b45309; --warn-soft: #fef3e2;
    --bad: #b91c1c; --bad-soft: #fde8e8; --ok: #15803d; --ok-soft: #e7f6ec;
  }
  * { box-sizing: border-box; }
  body { margin: 0; font: 14px/1.5 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; background: var(--bg); color: var(--text); }
  header { background: var(--card); border-bottom: 1px solid var(--line); padding: 14px 24px; display: flex; gap: 16px; align-items: center; flex-wrap: wrap; }
  header h1 { font-size: 17px; margin: 0 12px 0 0; }
  .chip { display: inline-flex; gap: 6px; align-items: center; padding: 3px 10px; border-radius: 999px; background: var(--bg); color: var(--muted); font-size: 12.5px; }
  .chip b { color: var(--text); font-weight: 600; }
  header .who { margin-left: auto; display: flex; gap: 6px; align-items: center; color: var(--muted); font-size: 12.5px; }
  header .who input { width: 220px; }
  main { display: grid; grid-template-columns: 320px 1fr; gap: 20px; padding: 20px 24px; max-width: 1320px; margin: 0 auto; }
  @media (max-width: 960px) { main { grid-template-columns: 1fr; } }
  .card { background: var(--card); border: 1px solid var(--line); border-radius: 12px; padding: 16px; }
  .card + .card { margin-top: 16px; }
  h2 { font-size: 14px; margin: 0 0 12px; }
  label { display: block; font-size: 12.5px; color: var(--muted); margin: 10px 0 4px; }
  input, select { width: 100%; padding: 8px 10px; border: 1px solid var(--line); border-radius: 8px; font: inherit; color: var(--text); background: #fff; }
  button { font: inherit; border: 1px solid var(--brand); background: var(--brand); color: #fff; font-weight: 600; padding: 9px 12px; border-radius: 8px; cursor: pointer; width: 100%; margin-top: 12px; }
  button:disabled { opacity: .5; cursor: not-allowed; }
  .drop { border: 2px dashed #c9d2dc; border-radius: 12px; padding: 22px 12px; text-align: center; color: var(--muted); cursor: pointer; background: #fbfcfd; }
  .drop.over { border-color: var(--brand); background: var(--brand-soft); color: var(--brand); }
  .muted { color: var(--muted); }
  .empty { color: var(--muted); text-align: center; padding: 48px 0; }
  .result { display: grid; grid-template-columns: minmax(0, 1.4fr) minmax(280px, 1fr); gap: 20px; }
  @media (max-width: 1100px) { .result { grid-template-columns: 1fr; } }
  .stage { position: relative; border-radius: 10px; overflow: hidden; background: #0f172a; line-height: 0; }
  .stage img { width: 100%; height: auto; display: block; }
  .tile { position: absolute; border: 1px solid rgba(255,255,255,.35); line-height: 1.2; }
  .tile span { position: absolute; left: 4px; top: 4px; font-size: 11.5px; font-weight: 600; padding: 2px 6px; border-radius: 6px; background: rgba(15,23,42,.72); color: #fff; max-width: calc(100% - 8px); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .tile.defect { border: 3px solid var(--c); background: color-mix(in srgb, var(--c) 18%, transparent); }
  .tile.uncertain { border: 2px dashed rgba(255,255,255,.7); }
  .tile.uncertain span { background: rgba(180,83,9,.85); }
  .toggle { display: flex; gap: 8px; align-items: center; margin-top: 8px; font-size: 12.5px; color: var(--muted); }
  .toggle input { width: auto; }
  .bars .b { margin: 8px 0; }
  .bars .t { display: flex; justify-content: space-between; font-size: 13px; }
  .bar { height: 8px; background: var(--bg); border-radius: 999px; overflow: hidden; margin-top: 3px; }
  .bar > div { height: 100%; background: var(--brand); }
  .finding { display: flex; gap: 10px; align-items: flex-start; padding: 9px 0; border-bottom: 1px solid var(--line); }
  .finding:last-child { border-bottom: 0; }
  .dot { width: 12px; height: 12px; border-radius: 4px; flex: none; margin-top: 4px; background: var(--c); }
  .pill { display: inline-block; padding: 2px 9px; border-radius: 999px; font-size: 12px; font-weight: 600; }
  .pill.ok { background: var(--ok-soft); color: var(--ok); } .pill.warn { background: var(--warn-soft); color: var(--warn); } .pill.bad { background: var(--bad-soft); color: var(--bad); }
  ul.notes { margin: 0; padding-left: 18px; color: var(--muted); font-size: 13px; }
  .hist { display: grid; grid-template-columns: repeat(auto-fill, minmax(64px, 1fr)); gap: 6px; }
  .hist img { width: 100%; aspect-ratio: 1; object-fit: cover; border-radius: 8px; cursor: pointer; border: 2px solid transparent; }
  .hist img.sel { border-color: var(--brand); }
  .legend { display: flex; flex-wrap: wrap; gap: 6px 12px; font-size: 12px; color: var(--muted); margin-top: 10px; }
  .legend i { display: inline-block; width: 10px; height: 10px; border-radius: 3px; margin-right: 4px; vertical-align: -1px; }
  pre.raw { margin: 0; padding: 8px 10px; background: #0f172a; color: #e2e8f0; border-radius: 8px; font-size: 11.5px; overflow: auto; max-height: 260px; line-height: 1.4; }
  details summary { cursor: pointer; color: var(--muted); font-size: 12.5px; margin-top: 12px; }
  #toast { position: fixed; bottom: 20px; left: 50%; transform: translateX(-50%); background: var(--bad); color: #fff; padding: 9px 16px; border-radius: 10px; opacity: 0; transition: opacity .2s; pointer-events: none; max-width: 90vw; }
  #toast.show { opacity: 1; }
</style>
</head>
<body>
<header>
  <h1>Thử đánh giá tình trạng tường</h1>
  <span class="chip">Model: <b id="c-model">chưa chạy</b></span>
  <span class="chip">Thời gian: <b id="c-time">–</b></span>
  <span class="who">Đăng nhập ảo <input id="who" value="thu-tuong:contractor" title="X-Dev-User: uid:role"></span>
</header>
<main>
  <div>
    <div class="card">
      <h2>Chọn ảnh tường</h2>
      <div class="drop" id="drop">Kéo thả ảnh vào đây<br>hoặc bấm để chọn (JPG, PNG, HEIC ≤ 15 MB)</div>
      <input type="file" id="file" accept="image/jpeg,image/png,image/heic,.heic" hidden>
      <label for="grid">Chia ô để khoanh chỗ lỗi</label>
      <select id="grid">
        <option value="1">Không chia (chỉ cả ảnh)</option>
        <option value="2">2 × 2</option>
        <option value="3" selected>3 × 3</option>
        <option value="4">4 × 4</option>
      </select>
      <button id="run" disabled>Đánh giá</button>
      <p class="muted" style="font-size:12.5px;margin:10px 0 0">Model train trên ảnh chụp cận một chỗ lỗi. Ảnh cả mảng tường thì xem kết quả từng ô.</p>
    </div>
    <div class="card">
      <h2>Ảnh đã thử</h2>
      <div class="hist" id="hist"><span class="muted">Chưa có</span></div>
    </div>
  </div>
  <div class="card" id="out"><div class="empty">Chọn ảnh rồi bấm Đánh giá.</div></div>
</main>
<div id="toast"></div>
<script>
const $ = (id) => document.getElementById(id);
const COLORS = {
  Algae: '#16a34a', Dampness: '#2563eb', Major_Crack: '#dc2626', Minor_Crack: '#f97316',
  Normal: '#64748b', Peeling: '#a855f7', Spalling: '#92400e', Stain: '#ca8a04',
};
const pct = (p) => (p * 100).toFixed(1) + '%';
const el = (tag, attrs = {}, ...kids) => {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) k === 'style' ? (e.style.cssText = v) : k === 'class' ? (e.className = v) : e.setAttribute(k, v);
  for (const k of kids) e.append(k);
  return e;
};
function toast(msg) { const t = $('toast'); t.textContent = msg; t.classList.add('show'); setTimeout(() => t.classList.remove('show'), 4000); }

let current = null; // { file, url }
const history = [];  // { url, result, name }

function pick(file) {
  if (!file) return;
  if (file.size > 15 * 1024 * 1024) return toast('Ảnh quá 15 MB');
  current = { file, url: URL.createObjectURL(file) };
  $('drop').textContent = file.name + ' (' + (file.size / 1024 / 1024).toFixed(1) + ' MB)';
  $('run').disabled = false;
}
$('drop').onclick = () => $('file').click();
$('file').onchange = (e) => pick(e.target.files[0]);
$('drop').ondragover = (e) => { e.preventDefault(); $('drop').classList.add('over'); };
$('drop').ondragleave = () => $('drop').classList.remove('over');
$('drop').ondrop = (e) => { e.preventDefault(); $('drop').classList.remove('over'); pick(e.dataTransfer.files[0]); };

$('run').onclick = async () => {
  if (!current) return;
  const fd = new FormData();
  fd.append('grid', $('grid').value);
  fd.append('file', current.file);
  $('run').disabled = true; $('run').textContent = 'Đang chạy model…';
  const t0 = performance.now();
  try {
    const res = await fetch('/v1/wall-condition/assess', { method: 'POST', body: fd, headers: { 'x-dev-user': $('who').value.trim() } });
    const body = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(body.error?.message || ('Lỗi ' + res.status));
    $('c-time').textContent = ((performance.now() - t0) / 1000).toFixed(1) + ' s';
    $('c-model').textContent = body.model || body.mode;
    const h = { url: current.url, result: body, name: current.file.name };
    history.unshift(h);
    renderHistory(h);
    render(h);
  } catch (e) {
    toast(e.message);
  } finally {
    $('run').disabled = false; $('run').textContent = 'Đánh giá';
  }
};

function renderHistory(sel) {
  const box = $('hist'); box.replaceChildren();
  for (const h of history) {
    const img = el('img', { src: h.url, title: h.name, class: h === sel ? 'sel' : '' });
    img.onclick = () => { renderHistory(h); render(h); };
    box.append(img);
  }
}

function render({ url, result: r, name }) {
  const out = $('out'); out.replaceChildren();
  // Ảnh + lưới ô
  const stage = el('div', { class: 'stage' }, el('img', { src: url, alt: name }));
  const showAll = el('input', { type: 'checkbox', id: 'showall' });
  for (const t of r.tiles) {
    const [x0, y0, x1, y1] = t.box;
    const defect = !t.uncertain && t.label !== 'Normal';
    const d = el('div', {
      class: 'tile' + (defect ? ' defect' : '') + (t.uncertain ? ' uncertain' : ''),
      style: 'left:' + x0 * 100 + '%;top:' + y0 * 100 + '%;width:' + (x1 - x0) * 100 + '%;height:' + (y1 - y0) * 100 + '%;--c:' + (COLORS[t.label] || '#fff'),
      title: t.labelVi + ' · ' + pct(t.confidence) + (t.uncertain ? ' (không chắc)' : ''),
    }, el('span', {}, t.labelVi + ' ' + pct(t.confidence)));
    d.dataset.defect = defect ? '1' : '';
    stage.append(d);
  }
  const applyFilter = () => stage.querySelectorAll('.tile').forEach((d) => { d.querySelector('span').style.display = showAll.checked || d.dataset.defect ? '' : 'none'; });
  showAll.onchange = applyFilter;
  const left = el('div', {}, stage);
  if (r.tiles.length) {
    left.append(el('label', { class: 'toggle' }, showAll, 'Hiện nhãn mọi ô (mặc định chỉ ô có lỗi)'));
    const lg = el('div', { class: 'legend' });
    for (const [k, c] of Object.entries(COLORS)) if (k !== 'Normal') lg.append(el('span', {}, el('i', { style: 'background:' + c }), k));
    lg.append(el('span', {}, el('i', { style: 'border:1px dashed #94a3b8' }), 'không chắc'));
    left.append(lg);
  }
  applyFilter();

  // Bên phải: cả ảnh, lỗi gợi ý, ghi chú
  const right = el('div');
  const top = r.overall[0];
  right.append(el('h2', {}, 'Cả ảnh'));
  right.append(el('div', {}, el('span', { class: 'pill ' + (r.overallUncertain ? 'warn' : top.label === 'Normal' ? 'ok' : 'bad') },
    top.labelVi + ' · ' + pct(top.p) + (r.overallUncertain ? ' · không chắc' : ''))));
  const bars = el('div', { class: 'bars' });
  for (const o of r.overall) {
    bars.append(el('div', { class: 'b' },
      el('div', { class: 't' }, el('span', {}, o.labelVi), el('b', {}, pct(o.p))),
      el('div', { class: 'bar' }, el('div', { style: 'width:' + o.p * 100 + '%;background:' + (COLORS[o.label] || 'var(--brand)') }))));
  }
  right.append(bars);

  right.append(el('h2', { style: 'margin-top:18px' }, 'Lỗi gợi ý (' + r.findings.length + ')'));
  if (!r.findings.length) right.append(el('p', { class: 'muted' }, 'Không thấy lỗi nào đủ tin cậy.'));
  for (const f of r.findings) {
    const where = [f.wholeImage ? 'cả ảnh' : null, f.tiles.length ? f.tiles.length + ' ô: ' + f.tiles.map(([a, b]) => '(' + (a + 1) + ',' + (b + 1) + ')').join(' ') : null].filter(Boolean).join(' · ');
    right.append(el('div', { class: 'finding', style: '--c:' + (COLORS[f.label] || '#999') },
      el('span', { class: 'dot' }),
      el('div', {}, el('b', {}, f.labelVi), el('div', { class: 'muted', style: 'font-size:12.5px' }, 'cao nhất ' + pct(f.maxConfidence) + ' · ' + where))));
  }
  const notes = el('ul', { class: 'notes', style: 'margin-top:14px' });
  for (const n of r.notes) notes.append(el('li', {}, n));
  right.append(notes);
  right.append(el('details', {}, el('summary', {}, 'JSON trả về'), el('pre', { class: 'raw' }, JSON.stringify(r, null, 2))));

  out.append(el('div', { class: 'result' }, left, right));
}
</script>
</body>
</html>
`;

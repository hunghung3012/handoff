import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { createMemoryStore } from '../src/store/memory-store.js';

describe('STORAGE_MODE=file', () => {
  const dirs: string[] = [];
  it('B1 [2.2]: chuyển dự án cũ đúng một lần, giữ nguyên snapshot', async () => {
    const dir = mkdtempSync(join(tmpdir(), 'handoff-'));
    dirs.push(dir);
    const file = join(dir, 'db.json');
    const estimates = [{ id: 'e', result: { region: 'ha-noi', totals: { total: { median: 120000 } } } }];
    const quotes = [{ id: 'q', amountVnd: 120000, snapshotHash: 'giữ nguyên' }];
    const contract = { quoteId: 'q', amountVnd: 120000 };
    writeFileSync(file, JSON.stringify({ projects: [
      { id: 'p', address: 'Hà Nội', region: 'ha-noi', contract }, { id: 'p2', region: 'ho-chi-minh' },
    ], estimates, quotes }));
    const old = createMemoryStore(file);
    expect(await old.projects.get('p')).toMatchObject({ region: 'da-nang', regionSource: 'manual', contract });
    expect(await old.projects.get('p2')).toMatchObject({ region: 'ho-chi-minh', regionSource: 'manual' });
    await old.projects.update('p', { region: 'ha-noi' });
    const reopened = createMemoryStore(file);
    expect((await reopened.projects.get('p'))?.region).toBe('ha-noi');
    expect(await reopened.estimates.get('e')).toEqual(estimates[0]);
    expect(await reopened.quotes.get('q')).toEqual(quotes[0]);
  });
  afterEach(() => dirs.splice(0).forEach((d) => rmSync(d, { recursive: true, force: true })));

  it('mở lại store vẫn còn dữ liệu', async () => {
    const dir = mkdtempSync(join(tmpdir(), 'handoff-'));
    dirs.push(dir);
    const file = join(dir, 'sub', 'db.json');

    const a = createMemoryStore(file);
    const c = await a.clients.create({ contractorId: 'tho1', name: 'Anh An', phoneE164: '+84901234567' });
    await a.clients.update(c.id, { name: 'Anh An (sửa)' });

    const b = createMemoryStore(file);
    expect((await b.clients.get(c.id))?.name).toBe('Anh An (sửa)');
    expect(await b.clients.findByIdentity('tho1', '+84901234567')).toBeTruthy();
  });

  it('dữ liệu trả ra là bản sao, sửa ngoài không làm đổi store', async () => {
    const s = createMemoryStore();
    const c = await s.clients.create({ contractorId: 't', name: 'A' });
    c.name = 'B';
    expect((await s.clients.get(c.id))?.name).toBe('A');
  });
});

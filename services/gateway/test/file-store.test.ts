import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { createMemoryStore } from '../src/store/memory-store.js';

describe('STORAGE_MODE=file', () => {
  const dirs: string[] = [];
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

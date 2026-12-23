import { randomUUID } from 'node:crypto';
import { sql } from 'kysely';
import { expect, it } from 'vitest';
import { MIGRATIONS, migrate } from '../src/store/pg/migrations.js';
import { createPgStore, dropSchema } from '../src/store/pg/pg-store.js';
import { setupContract, testApp, THO, post } from './helpers.js';

/** B1 [2.2]: chỉ mô phỏng quay về 0030 trên schema tạm của riêng test này. */
it.skipIf(process.env.TEST_STORE !== 'postgres')('0031 giữ nguyên dự toán, báo giá, hợp đồng và phát sinh', async () => {
  const schema = 't_region_' + randomUUID().replaceAll('-', '');
  const store = await createPgStore((process.env.TEST_DATABASE_URL || process.env.DATABASE_URL)!, schema);
  const db = store.db;
  try {
    const app = await testApp({ store });
    const { project } = await setupContract(app);
    const order = await post(app, '/v1/projects/' + project.id + '/change-orders', THO, {
      reason: 'Thêm', lines: [{ changeType: 'add', surface: 'wall', work: 'paint', quantity: '1' }],
    });
    expect(order.statusCode).toBe(201);
    await store.projects.update(project.id, { address: 'Hà Nội', region: 'ha-noi' });
    const snapshot = async () => ({
      contract: (await store.projects.get(project.id))!.contract,
      estimates: await store.estimates.listByProject(project.id),
      quotes: await store.quotes.listByProject(project.id),
      changes: await store.changeOrders.listByProject(project.id),
    });
    const before = await snapshot();
    const migration = MIGRATIONS.find((m) => m.name === '0031_project_region_source')!;
    await sql.raw('ALTER TABLE ' + schema + '.projects DROP COLUMN region_source').execute(db);
    await sql.raw("DELETE FROM " + schema + "._migrations WHERE name='0031_project_region_source'").execute(db);
    expect(await migrate(db, schema)).toEqual([migration.name]);
    expect(await store.projects.get(project.id)).toMatchObject({ region: 'da-nang', regionSource: 'manual' });
    expect(await snapshot()).toEqual(before);
    expect(await migrate(db, schema)).toEqual([]);
  } finally {
    await dropSchema(db, schema);
    await store.close();
  }
});

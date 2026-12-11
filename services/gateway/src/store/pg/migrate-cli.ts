/** pnpm db:migrate: chạy migration schema nghiệp vụ (DATABASE_URL, DB_SCHEMA trong .env). */
import { sql } from 'kysely';
import { loadConfig } from '../../config.js';
import { createPgStore } from './pg-store.js';

const config = loadConfig();
if (!config.DATABASE_URL) throw new Error('Thiếu DATABASE_URL trong services/gateway/.env');
const store = await createPgStore(config.DATABASE_URL, config.DB_SCHEMA);
const { rows } = await sql
  .raw<{ name: string }>(`SELECT name FROM ${config.DB_SCHEMA}._migrations ORDER BY name`)
  .execute(store.db);
console.log(`Schema ${config.DB_SCHEMA} đã có: ${rows.map((r) => r.name).join(', ')}`);
await store.close();

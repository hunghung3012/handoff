/**
 * pnpm db:import-json [đường dẫn]: chuyển dữ liệu STORAGE_MODE=file (.data/db.json) sang Postgres.
 * Giữ nguyên id; chạy lại không nhân đôi (bỏ qua id đã có). Thứ tự theo khoá ngoại.
 */
import { readFileSync } from 'node:fs';
import { loadConfig } from '../../config.js';
import { createPgStore } from './pg-store.js';

const ORDER = [
  'clients',
  'projects',
  'invites',
  'measurements',
  'estimates',
  'quotes',
  'changeOrders',
  'schedules',
  'scheduleTasks',
  'milestones',
  'progressUpdates',
  'punchItems',
  'photos',
  'contractors',
  'users',
] as const;

const config = loadConfig();
const file = process.argv[2] ?? config.DATA_FILE;
if (!config.DATABASE_URL) throw new Error('Thiếu DATABASE_URL trong services/gateway/.env');
const data = JSON.parse(readFileSync(file, 'utf8')) as Record<string, Record<string, unknown>[]>;
const store = await createPgStore(config.DATABASE_URL, config.DB_SCHEMA);
for (const name of ORDER) {
  const rows = data[name] ?? [];
  await store.importRows(name, rows);
  console.log(`${name}: ${rows.length}`);
}
await store.close();

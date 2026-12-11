import { z } from 'zod';

const Env = z.object({
  PORT: z.coerce.number().default(8080),
  HOST: z.string().default('0.0.0.0'),
  AUTH_MODE: z.enum(['dev', 'firebase']).default('dev'),
  STORAGE_MODE: z.enum(['memory', 'file', 'postgres', 'firestore']).default('memory'),
  DATABASE_URL: z.string().default(''),
  DB_SCHEMA: z.string().default('app'),
  DATA_FILE: z.string().default('.data/db.json'),
  ESTIMATOR_URL: z.string().default('http://localhost:8001'),
  VISION_URL: z.string().default('http://localhost:8002'),
  INTERNAL_KEY: z.string().default(''),
  CORS_ORIGINS: z.string().default(''),
  LOG_LEVEL: z.string().default('info'),
});

export type Config = z.infer<typeof Env>;

export function loadConfig(env: NodeJS.ProcessEnv = process.env): Config {
  return Env.parse(env);
}

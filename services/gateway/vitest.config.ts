import { defineConfig } from 'vitest/config';

// pnpm test:pg (= vitest run --mode pg): chạy cả bộ test trên Postgres thật.
export default defineConfig(({ mode }) => ({
  test: {
    env: mode === 'pg' ? { TEST_STORE: 'postgres' } : {},
    // Postgres: mỗi app tạo schema + migration, chậm hơn RAM.
    testTimeout: mode === 'pg' ? 30_000 : 5_000,
  },
}));
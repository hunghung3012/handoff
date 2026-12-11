import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';

export async function healthRoutes(app: FastifyInstance, { python }: Deps) {
  app.get('/health', async () => {
    const check = async (fn: () => Promise<unknown>) => {
      try {
        await fn();
        return 'ok';
      } catch {
        return 'down';
      }
    };
    const [estimator, vision] = await Promise.all([
      check(python.estimatorHealth),
      check(python.visionHealth),
    ]);
    return { status: 'ok', service: 'gateway', services: { estimator, vision } };
  });
}

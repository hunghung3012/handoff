import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';

/** D2: dự toán. Gateway KHÔNG tính tiền, chỉ chuyển sang estimator (ADR-0002). */
export async function estimatesRoutes(app: FastifyInstance, { python }: Deps) {
  app.post('/v1/estimates/calc', async (req) => {
    requireUser(req, 'contractor');
    return python.quoteCalc(req.body);
  });
}

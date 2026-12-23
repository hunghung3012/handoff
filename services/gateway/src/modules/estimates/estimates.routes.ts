import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { CompareEstimatesBody, CreateEstimateBody, RenameEstimateBody, WorkCode, WorkItemsQuery } from './estimates.schema.js';
import { estimatesService } from './estimates.service.js';

type P = { Params: { id: string } };

/** D2: dự toán. Gateway KHÔNG tính tiền, chỉ chuyển sang estimator (ADR-0002). Dự toán là nội bộ của thợ. */
export async function estimatesRoutes(app: FastifyInstance, deps: Deps) {
  const svc = estimatesService(deps);

  /** Tính thử nhanh (không lưu), body giống estimator /quote/calc. */
  app.post('/v1/estimates/calc', async (req) => {
    requireUser(req, 'contractor');
    return deps.python.quoteCalc(req.body);
  });

  app.get<P>('/v1/projects/:id/catalog/works', async (req) =>
    svc.catalog(requireUser(req, 'contractor'), req.params.id),
  );

  /** C2 [2.3]: tìm việc và xem hao phí theo khu vực giá của dự án thợ sở hữu. */
  app.get<P>('/v1/projects/:id/catalog/work-items', async (req) =>
    svc.workItems(requireUser(req, 'contractor'), req.params.id, WorkItemsQuery.parse(req.query)),
  );
  app.get<{ Params: { id: string; code: string } }>('/v1/projects/:id/catalog/work-items/:code', async (req) =>
    svc.workItem(requireUser(req, 'contractor'), req.params.id, WorkCode.parse(req.params.code)),
  );

  /** C1: tính thử (không lưu), cùng body với tạo dự toán. */
  app.post<P>('/v1/projects/:id/estimates/preview', async (req) =>
    svc.preview(requireUser(req, 'contractor'), req.params.id, CreateEstimateBody.parse(req.body)),
  );

  app.post<P>('/v1/projects/:id/estimates', async (req, reply) => {
    reply.status(201);
    return svc.create(requireUser(req, 'contractor'), req.params.id, CreateEstimateBody.parse(req.body));
  });

  app.get<P>('/v1/projects/:id/estimates', async (req) => ({
    items: await svc.list(requireUser(req, 'contractor'), req.params.id),
  }));

  app.get<P>('/v1/estimates/:id', async (req) => svc.get(requireUser(req, 'contractor'), req.params.id));

  app.patch<P>('/v1/estimates/:id', async (req) =>
    svc.rename(requireUser(req, 'contractor'), req.params.id, RenameEstimateBody.parse(req.body).name),
  );

  /** C4: so phương án. */
  app.post<P>('/v1/projects/:id/estimates/compare', async (req) =>
    svc.compare(requireUser(req, 'contractor'), req.params.id, CompareEstimatesBody.parse(req.body)),
  );
}

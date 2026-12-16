import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { devLoginAllowed, requireUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { AssignBody, bankTransfersService, CreateTransferBody, OverpaymentBody, SimulateBody } from './bank-transfers.service.js';
import { DEV_PAGE_HTML } from './dev-page.js';
import { fromSepay, SepayPayload, verifySepay } from './sepay.js';

type P = { Params: { id: string } };

/**
 * G4: chuyển khoản VietQR + webhook SePay (ADR-0011).
 * Bản thử nghiệm độc lập: chưa gắn đợt thanh toán / dự án, chưa có màn Flutter. Trang test: GET /dev/bank-transfers.
 */
export async function bankTransfersRoutes(app: FastifyInstance, deps: Deps) {
  const svc = bankTransfersService(deps);
  const dev = devLoginAllowed(deps.config);

  app.get('/v1/bank-transfers/config', async (req) => svc.config(requireUser(req, 'contractor')));
  app.get('/v1/bank-transfers', async (req) => ({ items: await svc.list(requireUser(req, 'contractor')) }));
  app.post('/v1/bank-transfers', async (req, reply) =>
    reply.code(201).send(await svc.create(requireUser(req, 'contractor'), CreateTransferBody.parse(req.body))),
  );
  // SSE: đẩy thay đổi (tiền vào, đổi trạng thái) cho màn đang mở thay vì hỏi lại định kỳ.
  // EventSource của trình duyệt không gửi được header Authorization → app dùng fetch đọc luồng (web test, Flutter http).
  app.get('/v1/bank-transfers/events', async (req, reply) => {
    const user = requireUser(req, 'contractor');
    reply.hijack();
    const res = reply.raw;
    res.writeHead(200, {
      ...(reply.getHeaders() as Record<string, string>), // giữ header CORS đã gắn
      'content-type': 'text/event-stream; charset=utf-8',
      'cache-control': 'no-cache, no-transform',
      connection: 'keep-alive',
      'x-accel-buffering': 'no', // proxy (nginx, đường hầm) không gom buffer
    });
    res.write('retry: 3000\n\nevent: ready\ndata: {}\n\n');
    const offs = svc.channels(user).map((ch) =>
      svc.events.subscribe(ch, (e) => res.write(`event: transfer\ndata: ${JSON.stringify(e)}\n\n`)),
    );
    // Giữ kết nối qua proxy hay cắt kết nối im lặng.
    const ping = setInterval(() => res.write(': ping\n\n'), 20_000);
    req.raw.on('close', () => {
      clearInterval(ping);
      offs.forEach((off) => off());
    });
  });
  app.get('/v1/bank-transfers/unmatched', async (req) => ({ items: await svc.unmatched(requireUser(req, 'contractor')) }));
  app.get<P>('/v1/bank-transfers/:id', async (req) => svc.get(requireUser(req, 'contractor'), req.params.id));
  app.get<P>('/v1/bank-transfers/:id/qr.svg', async (req, reply) =>
    reply.type('image/svg+xml').send(await svc.qrSvg(requireUser(req, 'contractor'), req.params.id)),
  );
  app.get<P>('/v1/bank-transfers/:id/receipt.pdf', async (req, reply) => {
    const { pdf, filename } = await svc.receipt(requireUser(req, 'contractor'), req.params.id);
    return reply.header('content-type', 'application/pdf').header('content-disposition', `attachment; filename="${filename}"`).send(pdf);
  });
  app.post<P>('/v1/bank-transfers/:id/overpayment', async (req) =>
    svc.resolveOverpayment(requireUser(req, 'contractor'), req.params.id, OverpaymentBody.parse(req.body)),
  );
  app.post<P>('/v1/bank-transfers/:id/cancel', async (req) => svc.cancel(requireUser(req, 'contractor'), req.params.id));
  app.post<{ Params: { txId: string } }>('/v1/bank-transactions/:txId/assign', async (req) =>
    svc.assign(requireUser(req, 'contractor'), req.params.txId, AssignBody.parse(req.body).requestId),
  );

  // Webhook cần body gốc (byte) để kiểm HMAC → plugin con có bộ đọc JSON riêng, không ảnh hưởng route khác.
  await app.register(async (hook) => {
    hook.addContentTypeParser('application/json', { parseAs: 'string' }, (_req, body, done) => done(null, body));
    hook.post('/v1/webhooks/sepay', async (req, reply) => {
      const raw = typeof req.body === 'string' ? req.body : '';
      verifySepay(deps.config, req.headers, raw);
      let json: unknown;
      try {
        json = JSON.parse(raw);
      } catch {
        throw new AppError('VALIDATION_ERROR', 'Webhook không phải JSON (chọn kiểu application/json trên SePay)');
      }
      const r = await svc.ingest(fromSepay(SepayPayload.parse(json)));
      req.log.info({ txId: r.tx.id, match: r.tx.match, duplicate: r.duplicate, code: r.tx.code }, 'sepay webhook');
      // SePay chỉ coi là thành công khi HTTP 200 + {"success": true}.
      return reply.code(200).send({ success: true });
    });
  });

  if (!dev) return;
  // Chỉ dev/test (AUTH_MODE=dev hoặc ALLOW_DEV_LOGIN=true): giả chuyển khoản + trang web thử.
  app.post('/v1/dev/bank-transfers/simulate', async (req) => svc.simulate(requireUser(req, 'contractor'), SimulateBody.parse(req.body)));
  app.get('/dev/bank-transfers', async (_req, reply) => reply.type('text/html; charset=utf-8').send(DEV_PAGE_HTML));
}

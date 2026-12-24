import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Config } from '../../config.js';
import { devLoginAllowed } from '../../shared/auth.js';
import { EditBody, InspectBody, MessageBody as AssistantMessageBody, ProposalBody, RetextureBody } from '../assistant/assistant.schema.js';
import { CommitBody, MessageBody as ImportMessageBody } from '../material-imports/material-imports.service.js';

/**
 * Tài liệu API cho người test (Postman / Swagger UI): `GET /v1/openapi.json` và `GET /v1/docs`.
 *
 * Route của gateway kiểm dữ liệu bằng zod trong handler (không khai schema Fastify), nên danh sách đường dẫn lấy tự
 * động từ hook `onRoute` (route mới tự có mặt), còn thân request mẫu chỉ khai cho các luồng hay test ở [BODIES]
 * (sinh JSON Schema thẳng từ zod). Chỉ bật khi API_DOCS=true, hoặc API_DOCS=auto (mặc định) và đăng nhập ảo đang
 * được phép: production (AUTH_MODE=firebase, ALLOW_DEV_LOGIN=false) không có 2 đường dẫn này.
 */
export const apiDocsEnabled = (config: Config) =>
  config.API_DOCS === 'true' || (config.API_DOCS === 'auto' && devLoginAllowed(config));

export const API_DOCS_PATHS = ['/v1/openapi.json', '/v1/docs'];

type RouteInfo = { method: string; url: string };
type Body = { schema?: z.ZodType; example?: unknown; multipart?: Record<string, 'file' | 'files' | 'string'>; summary?: string; accepted?: boolean };

/** Thân request mẫu cho các luồng AI (C5 chat dự toán, C6 nhập vật liệu). Khoá: "METHOD /đường/dẫn/:param". */
const BODIES: Record<string, Body> = {
  'POST /v1/me/materials/imports': {
    summary: 'Tạo phiên nhập qua AI (không file → phiên rỗng, dùng lại phiên rỗng cũ)',
    schema: z.strictObject({ mode: z.literal('ai').optional() }),
    example: { mode: 'ai' },
  },
  'POST /v1/me/materials/imports/:id/files': {
    summary: 'Tải 1 hoặc nhiều file (xlsx, csv, pdf, ảnh) vào phiên; trả danh sách ngay, đọc + lượt AI chạy nền',
    multipart: { file: 'files' },
  },
  'POST /v1/me/materials/imports/:id/messages': {
    summary: 'Nhắn AI nhập vật liệu (ngoài phạm vi → câu từ chối cố định)',
    schema: ImportMessageBody,
    example: { text: 'Giá trong file đã gồm VAT chưa?' },
  },
  'POST /v1/me/materials/imports/:id/commit': { summary: 'Nhập các dòng hợp lệ vào "Vật liệu của tôi"', schema: CommitBody, example: { skipRefs: [] } },
  'POST /v1/projects/:id/assistant/conversations': { summary: 'Tạo cuộc chat AI dự toán của dự án' },
  'POST /v1/assistant/conversations/:id/messages': {
    summary: 'Nhắn trợ lý vật liệu (text / photoId / event)',
    schema: AssistantMessageBody,
    example: { text: 'Gợi ý gạch lát sàn phòng khách, phân khúc trung bình' },
  },
  'PUT /v1/assistant/conversations/:id/proposal': { summary: 'Lưu danh sách vật liệu thợ đã sửa', schema: ProposalBody },
  'POST /v1/assistant/conversations/:id/image': { summary: 'Chọn ảnh phòng và bề mặt trong danh sách đã chốt' },
  'POST /v1/assistant/conversations/:id/retexture/inspect': { summary: 'Đọc ảnh phòng', schema: InspectBody },
  'POST /v1/assistant/conversations/:id/retexture': {
    summary: 'Vẽ lại phòng trong nền', schema: RetextureBody, accepted: true,
    example: { photoId: 'id-anh', surfaces: ['floor'], furniture: { mode: 'keep_all', keep: [] } },
  },
  'POST /v1/assistant/conversations/:id/retexture/edit': {
    summary: 'Xác nhận thay đổi trên ảnh gần nhất', schema: EditBody, accepted: true,
    example: { changes: [{ target: 'floor', action: 'change', object: null, value: 'tông tối hơn' }] },
  },
  'POST /v1/assistant/conversations/:id/finalize': { summary: 'Chốt gửi khách' },
};

const toPath = (url: string) => url.replace(/:([A-Za-z0-9_]+)/g, '{$1}');

/** Nhóm theo đoạn đầu sau /v1 (bỏ "me"), vd. /v1/me/materials/imports → "materials". */
function tagOf(url: string) {
  const parts = url.split('/').filter(Boolean);
  const rest = parts[0] === 'v1' ? parts.slice(1) : parts;
  const first = rest[0] === 'me' ? rest[1] : rest[0];
  return first?.startsWith(':') ? 'other' : (first ?? 'root');
}

export function buildOpenApi(routes: RouteInfo[], config: Config) {
  const paths: Record<string, Record<string, unknown>> = {};
  for (const r of routes) {
    const method = r.method.toLowerCase();
    if (method === 'head' || method === 'options' || API_DOCS_PATHS.includes(r.url) || r.url.endsWith('/ws')) continue;
    const params = [...r.url.matchAll(/:([A-Za-z0-9_]+)/g)].map((m) => ({
      name: m[1],
      in: 'path',
      required: true,
      schema: { type: 'string' },
    }));
    const body = BODIES[`${r.method} ${r.url}`];
    const op: Record<string, unknown> = {
      tags: [tagOf(r.url)],
      summary: body?.summary ?? `${r.method} ${r.url}`,
      responses: { default: { description: 'Lỗi: { error: { code, message } }' },
        ...(body?.accepted ? { '202': { description: 'Hội thoại có tin image đang tạo (generating)' } } : { '2XX': { description: 'Thành công' } }) },
    };
    if (params.length) op.parameters = params;
    if (body?.schema || body?.example !== undefined) {
      const schema = body.schema ? z.toJSONSchema(body.schema, { io: 'input', unrepresentable: 'any' }) : { type: 'object' };
      delete (schema as Record<string, unknown>).$schema;
      op.requestBody = { content: { 'application/json': { schema, ...(body.example !== undefined ? { example: body.example } : {}) } } };
    } else if (body?.multipart) {
      const properties = Object.fromEntries(
        Object.entries(body.multipart).map(([k, t]) => [
          k,
          t === 'files' ? { type: 'array', items: { type: 'string', format: 'binary' } } : t === 'file' ? { type: 'string', format: 'binary' } : { type: 'string' },
        ]),
      );
      op.requestBody = { required: true, content: { 'multipart/form-data': { schema: { type: 'object', properties } } } };
    }
    (paths[toPath(r.url)] ??= {})[method] = op;
  }
  const sorted = Object.fromEntries(Object.entries(paths).sort(([a], [b]) => a.localeCompare(b)));
  return {
    openapi: '3.1.0',
    info: {
      title: 'Handoff gateway',
      version: '0.1.0',
      description:
        'API app gọi (cổng duy nhất). Dev: header `X-Dev-User: uid:role[:phone][:email]` (vd. `tho1:contractor`, ' +
        '`kh1:client`, `ad1:admin`). Firebase: `Authorization: Bearer <ID token>`. Lỗi luôn có dạng ' +
        '`{ "error": { "code", "message" } }`. Tài liệu này chỉ bật ở môi trường dev.',
    },
    servers: [{ url: `http://localhost:${config.PORT}` }],
    components: {
      securitySchemes: {
        devUser: { type: 'apiKey', in: 'header', name: 'X-Dev-User', description: 'Đăng nhập ảo, vd. tho1:contractor' },
        bearer: { type: 'http', scheme: 'bearer', description: 'Firebase ID token' },
      },
    },
    security: [{ devUser: [] }, { bearer: [] }],
    paths: sorted,
  };
}

/** Swagger UI tải từ CDN (chỉ dev, không thêm gói npm). */
const DOCS_HTML = `<!doctype html>
<html lang="vi"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Handoff gateway API</title>
<link rel="stylesheet" href="https://unpkg.com/swagger-ui-dist@5/swagger-ui.css"></head>
<body><div id="ui"></div>
<script src="https://unpkg.com/swagger-ui-dist@5/swagger-ui-bundle.js"></script>
<script>SwaggerUIBundle({ url: '/v1/openapi.json', dom_id: '#ui', persistAuthorization: true });</script>
</body></html>`;

/**
 * Gọi TRƯỚC khi đăng ký các module route: hook `onRoute` của app gốc thấy cả route đăng ký sau đó trong plugin con.
 */
export function apiDocs(app: FastifyInstance, config: Config) {
  if (!apiDocsEnabled(config)) return;
  const routes: RouteInfo[] = [];
  app.addHook('onRoute', (r) => {
    for (const method of [r.method].flat()) routes.push({ method, url: r.url });
  });
  let doc: ReturnType<typeof buildOpenApi> | undefined;
  app.get('/v1/openapi.json', async () => (doc ??= buildOpenApi(routes, config)));
  app.get('/v1/docs', async (_req, reply) => reply.type('text/html; charset=utf-8').send(DOCS_HTML));
}

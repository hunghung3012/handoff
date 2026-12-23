import cors from '@fastify/cors';
import multipart from '@fastify/multipart';
import Fastify from 'fastify';
import { createPythonServices } from './clients/python.js';
import { loadConfig, type Config } from './config.js';
import { createGeoProvider } from './geo/index.js';
import { createShopSearch } from './shops/index.js';
import { shopsRoutes } from './modules/shops/shops.routes.js';
import { createMarketPrices } from './market/index.js';
import { marketRoutes } from './modules/market/market.routes.js';
import type { Deps } from './deps.js';
import { acceptanceRoutes } from './modules/acceptance/acceptance.routes.js';
import { adminRoutes } from './modules/admin/admin.routes.js';
import { apiDocs } from './modules/api-docs/api-docs.routes.js';
import { assistantRoutes } from './modules/assistant/assistant.routes.js';
import { bankTransfersRoutes } from './modules/bank-transfers/bank-transfers.routes.js';
import { catalogRoutes } from './modules/catalog/catalog.routes.js';
import { changeOrdersRoutes } from './modules/change-orders/change-orders.routes.js';
import { documentsRoutes } from './modules/documents/documents.routes.js';
import { clientsRoutes } from './modules/clients/clients.routes.js';
import { estimatesRoutes } from './modules/estimates/estimates.routes.js';
import { geoRoutes } from './modules/geo/geo.routes.js';
import { authRoutes } from './modules/auth/auth.routes.js';
import { chatsRoutes } from './modules/chats/chats.routes.js';
import { chatsWsRoutes } from './modules/chats/chats.ws.js';
import { createMemoryChatHub } from './realtime/chat-hub.js';
import websocket from '@fastify/websocket';
import { healthRoutes } from './modules/health/health.routes.js';
import { invitesRoutes } from './modules/invites/invites.routes.js';
import { materialImportsRoutes } from './modules/material-imports/material-imports.routes.js';
import { projectsRoutes } from './modules/projects/projects.routes.js';
import { paymentsRoutes } from './modules/payments/payments.routes.js';
import { paymentsService } from './modules/payments/payments.service.js';
import { photosRoutes } from './modules/photos/photos.routes.js';
import { previewsRoutes } from './modules/previews/previews.routes.js';
import { profilesRoutes } from './modules/profiles/profiles.routes.js';
import { quotesRoutes } from './modules/quotes/quotes.routes.js';
import { reviewsRoutes } from './modules/reviews/reviews.routes.js';
import { roomConditionsRoutes } from './modules/room-conditions/room-conditions.routes.js';
import { roomsRoutes } from './modules/rooms/rooms.routes.js';
import { wallConditionRoutes } from './modules/wall-condition/wall-condition.routes.js';
import { warrantyRoutes } from './modules/warranty/warranty.routes.js';
import { registerAuth } from './shared/auth.js';
import { createFirebaseVerifier } from './shared/token-verifier.js';
import { errorHandler } from './shared/errors.js';
import { createMemoryStore } from './store/memory-store.js';
import { createPgStore } from './store/pg/pg-store.js';
import type { Store } from './store/store.js';
import { createCloudinaryStorage, createFakeStorage, type FileStorage } from './storage/file-storage.js';

function createFileStorage(config: Config): FileStorage {
  const { CLOUDINARY_CLOUD_NAME: cloudName, CLOUDINARY_API_KEY: apiKey, CLOUDINARY_API_SECRET: apiSecret } = config;
  return cloudName && apiKey && apiSecret ? createCloudinaryStorage({ cloudName, apiKey, apiSecret }) : createFakeStorage();
}

async function createStore(config: Config): Promise<Store & { close?: () => Promise<void> }> {
  if (config.STORAGE_MODE === 'memory') return createMemoryStore();
  if (config.STORAGE_MODE === 'file') return createMemoryStore(config.DATA_FILE);
  if (!config.DATABASE_URL) throw new Error('STORAGE_MODE=postgres cần DATABASE_URL (xem docs/setup/local-environment.md)');
  return createPgStore(config.DATABASE_URL, config.DB_SCHEMA);
}

export async function buildApp(overrides: Partial<Deps> = {}, logger: boolean | object = false) {
  const config: Config = overrides.config ?? loadConfig();
  const deps: Deps = {
    config,
    store: overrides.store ?? (await createStore(config)),
    python: overrides.python ?? createPythonServices(config),
    files: overrides.files ?? createFileStorage(config),
    geo: overrides.geo ?? createGeoProvider(config),
    shops: overrides.shops !== undefined ? overrides.shops : createShopSearch(config),
    market: overrides.market !== undefined ? overrides.market : createMarketPrices(config),
    verifier: overrides.verifier ?? createFirebaseVerifier(config.FIREBASE_PROJECT_ID || undefined, {
        maxSessionMs: config.SESSION_MAX_HOURS * 3_600_000,
        revocationTtlMs: config.AUTH_REVOCATION_CHECK_S * 1000,
      }),
    chatHub: overrides.chatHub ?? createMemoryChatHub(),
  };

  const app = Fastify({ logger });
  const allowed = config.CORS_ORIGINS.split(',').map((s) => s.trim()).filter(Boolean);
  await app.register(cors, {
    // Dev: mọi localhost (Flutter web đổi port mỗi lần chạy). ADR-0004
    origin: allowed.length ? allowed : [/^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/],
    allowedHeaders: ['content-type', 'authorization', 'x-dev-user'],
    methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'],
  });
  app.setErrorHandler(errorHandler);
  // Ảnh (ảnh dự án, logo): HEIC/JPG điện thoại thường 1–8 MB, tối đa 10 ảnh/lần.
  await app.register(multipart, { limits: { fileSize: 25 * 1024 * 1024, files: 10 } });
  // E7 [4]: WebSocket chat (app chỉ gửi typing / ping, tin nhắn lớn đi HTTP).
  await app.register(websocket, { options: { maxPayload: 4096 } });
  const store = deps.store as Store & { close?: () => Promise<void> };
  if (!overrides.store && store.close) app.addHook('onClose', () => store.close!());
  registerAuth(app, config, deps.store, deps.verifier);

  // Tài liệu API (chỉ dev): đặt trước các module để hook onRoute thấy mọi route.
  apiDocs(app, config);
  // Thêm module mới: import và đăng ký ở đây.
  await app.register(healthRoutes, deps);
  await app.register(authRoutes, deps);
  await app.register(clientsRoutes, deps);
  await app.register(projectsRoutes, deps);
  await app.register(invitesRoutes, deps);
  await app.register(estimatesRoutes, deps);
  await app.register(catalogRoutes, deps);
  // Số 13: nhập vật liệu từ file (theo mẫu / qua AI).
  await app.register(materialImportsRoutes, deps);
  await app.register(photosRoutes, deps);
  await app.register(profilesRoutes, deps);
  await app.register(roomsRoutes, deps);
  await app.register(previewsRoutes, deps);
  // Duyệt báo giá → sinh lịch đợt thanh toán (G1).
  await app.register(quotesRoutes, {
    ...deps,
    onApproved: (q, p, s) => paymentsService({ ...deps, store: s }).onApproved(q, p),
  });
  await app.register(paymentsRoutes, deps);
  await app.register(changeOrdersRoutes, deps);
  await app.register(acceptanceRoutes, deps);
  await app.register(warrantyRoutes, deps);
  await app.register(reviewsRoutes, deps);
  await app.register(documentsRoutes, deps);
  await app.register(geoRoutes, deps);
  await app.register(adminRoutes, deps);
  await app.register(assistantRoutes, deps);
  // G4: chuyển khoản VietQR + webhook SePay (thử nghiệm, chưa gắn đợt thanh toán).
  await app.register(bankTransfersRoutes, deps);
  // B6: gợi ý tình trạng tường từ ảnh (thử nghiệm, chưa gắn dự án / ảnh B2).
  await app.register(wallConditionRoutes, deps);
  // B6: tình trạng khu vực từ ảnh tường (lưu theo khu vực, AI dự toán đọc khi đã xác nhận).
  await app.register(roomConditionsRoutes, deps);
  // C7: tìm cửa hàng vật tư quanh vị trí của thợ (Serper / Google Maps).
  await app.register(shopsRoutes, deps);
  await app.register(marketRoutes, deps);
  // E7: nhắn tin thợ ↔ khách (ADR-0015).
  await app.register(chatsRoutes, deps);
  await app.register(chatsWsRoutes, deps);
  return app;
}

import { z } from 'zod';

const Env = z.object({
  PORT: z.coerce.number().default(8080),
  HOST: z.string().default('0.0.0.0'),
  AUTH_MODE: z.enum(['dev', 'firebase']).default('dev'),
  // Ở AUTH_MODE=firebase vẫn cho đăng nhập ảo (X-Dev-User) để test. Production: false.
  ALLOW_DEV_LOGIN: z
    .enum(['true', 'false'])
    .default('false')
    .transform((v) => v === 'true'),
  // Firebase Admin đọc GOOGLE_APPLICATION_CREDENTIALS (đường dẫn service account JSON trong .secrets/).
  FIREBASE_PROJECT_ID: z.string().default(''),
  // Phiên đăng nhập Firebase tối đa (giờ, tính từ lúc đăng nhập); app tự đăng xuất cùng mốc (SESSION_HOURS).
  SESSION_MAX_HOURS: z.coerce.number().positive().default(10),
  // Nhớ kết quả "token bị thu hồi / tài khoản bị khoá chưa" theo uid (giây): khỏi hỏi Firebase ở mọi request.
  AUTH_REVOCATION_CHECK_S: z.coerce.number().int().nonnegative().default(300),
  // Firestore bỏ theo ADR-0006 (dữ liệu nghiệp vụ ở Postgres).
  STORAGE_MODE: z.enum(['memory', 'file', 'postgres']).default('memory'),
  DATABASE_URL: z.string().default(''),
  DB_SCHEMA: z.string().default('app'),
  // Ảnh (ADR-0007). Thiếu 1 trong 3 → FakeStorage (RAM, chỉ cho test/dev).
  CLOUDINARY_CLOUD_NAME: z.string().default(''),
  CLOUDINARY_API_KEY: z.string().default(''),
  CLOUDINARY_API_SECRET: z.string().default(''),
  /** C6 [1]: mỗi file tối đa 10 MiB theo giới hạn extract của estimator. */
  MATERIAL_IMPORT_MAX_BYTES: z.coerce.number().int().positive().max(10 * 1024 * 1024).default(10 * 1024 * 1024),
  // Bản đồ: có MAPBOX_TOKEN → geocoding Mapbox; không có → Nominatim (OSM), chỉ dev, ≤ 1 req/s.
  MAPBOX_TOKEN: z.string().default(''),
  GEOCODER_USER_AGENT: z.string().default('Handoff-DATN/0.1 (dev; github.com/hunghung3012/handoff)'),
  // Giới hạn kết quả theo quốc gia / ngôn ngữ địa chỉ; cache dò địa chỉ; số lần gọi /v1/geo/* mỗi phút / người dùng.
  GEO_COUNTRY: z.string().default('vn'),
  GEO_LANGUAGE: z.string().default('vi'),
  GEO_CACHE_TTL_S: z.coerce.number().int().positive().default(600),
  GEO_CACHE_MAX: z.coerce.number().int().positive().default(1000),
  GEO_RATE_PER_MIN: z.coerce.number().int().positive().default(60),
  // C7 tìm cửa hàng vật tư gần nhất: Serper (Google Maps qua API). Không có key → API báo chưa cấu hình.
  SERPER_API_KEY: z.string().default(''),
  // File danh sách từ khoá mặc định (JSON), đường dẫn tính từ thư mục chạy gateway.
  SHOP_KEYWORDS_FILE: z.string().default('../../data/shop-search/keywords.json'),
  // Nhớ kết quả cùng từ khoá + khu vực (~1 km) bao lâu (giây), mặc định 24 giờ.
  SHOP_SEARCH_CACHE_TTL_S: z.coerce.number().int().positive().default(86_400),
  SHOP_SEARCH_CACHE_MAX: z.coerce.number().int().positive().default(2000),
  // Zoom Google Maps khi tìm quanh điểm (14 ≈ vài km), số lần tìm mỗi phút / người dùng.
  SHOP_SEARCH_ZOOM: z.coerce.number().int().min(10).max(18).default(14),
  SHOP_SEARCH_RATE_PER_MIN: z.coerce.number().int().positive().default(10),
  // Chỉ giữ tiệm trong bán kính (km, đường chim bay) và tối đa bao nhiêu tiệm gần nhất mỗi lần tìm.
  SHOP_SEARCH_RADIUS_KM: z.coerce.number().positive().default(15),
  SHOP_SEARCH_MAX_RESULTS: z.coerce.number().int().positive().default(100),
  // C8 Thị trường: nhóm phổ biến + danh sách sàn; số lần tìm mỗi phút / thợ (mỗi lần = 2 lượt Serper, không cache).
  MARKET_CONFIG_FILE: z.string().default('../../data/market-search/config.json'),
  MARKET_SEARCH_RATE_PER_MIN: z.coerce.number().int().positive().default(10),
  DATA_FILE: z.string().default('.data/db.json'),
  ESTIMATOR_URL: z.string().default('http://localhost:8001'),
  VISION_URL: z.string().default('http://localhost:8002'),
  // C5 trợ lý vật liệu (services/assistant).
  ASSISTANT_URL: z.string().default('http://localhost:8003'),
  INTERNAL_KEY: z.string().default(''),
  // Quản trị (J1 nạp giá): uid tài khoản admin, cách nhau dấu phẩy. Đăng nhập ảo vai 'admin' cũng là admin (chỉ dev).
  ADMIN_UIDS: z
    .string()
    .default('')
    .transform((v) => v.split(',').map((x) => x.trim()).filter(Boolean)),
  // G4 chuyển khoản VietQR (ADR-0011). Tài khoản nhận tiền: tạm 1 tài khoản trong .env, sau này lấy từ hồ sơ thợ.
  VIETQR_BANK_BIN: z.string().regex(/^(\d{6})?$/, 'VIETQR_BANK_BIN là mã BIN 6 số (NAPAS)').default(''),
  VIETQR_ACCOUNT_NO: z.string().regex(/^[0-9A-Za-z]{0,19}$/, 'VIETQR_ACCOUNT_NO chỉ gồm chữ/số, tối đa 19 ký tự').default(''),
  VIETQR_ACCOUNT_NAME: z.string().default(''),
  VIETQR_BANK_NAME: z.string().default(''),
  // Tiền tố mã thanh toán (nội dung chuyển khoản), phải trùng cấu hình "Cấu trúc mã thanh toán" trên SePay.
  PAYMENT_CODE_PREFIX: z.string().regex(/^[A-Z]{2,5}$/, 'PAYMENT_CODE_PREFIX: 2–5 chữ in hoa').default('HD'),
  // Webhook SePay: xác thực bằng API Key (header "Authorization: Apikey ...") hoặc HMAC-SHA256 (X-SePay-Signature).
  SEPAY_WEBHOOK_AUTH: z.enum(['apikey', 'hmac']).default('apikey'),
  SEPAY_WEBHOOK_API_KEY: z.string().default(''),
  SEPAY_WEBHOOK_SECRET: z.string().default(''),
  CORS_ORIGINS: z.string().default(''),
  // Tài liệu API (GET /v1/docs, /v1/openapi.json cho Postman): auto = bật khi đăng nhập ảo được phép (dev).
  API_DOCS: z.enum(['auto', 'true', 'false']).default('auto'),
  LOG_LEVEL: z.string().default('info'),
});

export type Config = z.infer<typeof Env>;

export function loadConfig(env: NodeJS.ProcessEnv = process.env): Config {
  return Env.parse(env);
}

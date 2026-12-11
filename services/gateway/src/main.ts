import { buildApp } from './app.js';
import { loadConfig } from './config.js';

const config = loadConfig();
const app = await buildApp({ config }, { level: config.LOG_LEVEL });

await app.listen({ port: config.PORT, host: config.HOST });
app.log.info(`gateway: auth=${config.AUTH_MODE} storage=${config.STORAGE_MODE}`);

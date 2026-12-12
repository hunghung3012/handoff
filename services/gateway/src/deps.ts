import type { PythonServices } from './clients/python.js';
import type { Config } from './config.js';
import type { GeoProvider } from './geo/index.js';
import type { FileStorage } from './storage/file-storage.js';
import type { TokenVerifier } from './shared/token-verifier.js';
import type { Store } from './store/store.js';

/** Những gì module cần. Test truyền bản giả vào buildApp(). */
export interface Deps {
  config: Config;
  store: Store;
  python: PythonServices;
  files: FileStorage;
  geo: GeoProvider;
  verifier: TokenVerifier;
}

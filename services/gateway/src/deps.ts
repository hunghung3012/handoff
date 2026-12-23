import type { PythonServices } from './clients/python.js';
import type { Config } from './config.js';
import type { ChatHub } from './realtime/chat-hub.js';
import type { GeoProvider } from './geo/index.js';
import type { ShopSearchProvider } from './shops/index.js';
import type { MarketPriceProvider } from './market/index.js';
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
  /** C7 tìm cửa hàng; null khi chưa có SERPER_API_KEY. */
  shops: ShopSearchProvider | null;
  /** C8 giá thị trường; null khi chưa có SERPER_API_KEY. */
  market: MarketPriceProvider | null;
  verifier: TokenVerifier;
  /** E7 [4]: phát sự kiện chat realtime (bản RAM, ADR-0015). */
  chatHub: ChatHub;
}

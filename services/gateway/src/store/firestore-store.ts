import type { Store } from './store.js';

/**
 * STORAGE_MODE=firestore. TODO(giai đoạn 1): cài từng hàm theo Store bằng firebase-admin/firestore.
 * Collection và index: docs/02-architecture/data-model.md.
 */
export function createFirestoreStore(): Store {
  throw new Error(
    'Firestore store chưa cài. Dùng STORAGE_MODE=memory, hoặc cài src/store/firestore-store.ts',
  );
}

import type {
  AppUser,
  ChangeOrder,
  ChatAttachment,
  ChatConversation,
  ChatMessage,
  Client,
  ContractorMaterial,
  ContractorProfile,
  Estimate,
  Invite,
  MarketSearch,
  Measurement,
  MaterialImport,
  MaterialImportFile,
  MaterialPriceEntry,
  Photo,
  Milestone,
  ProgressUpdate,
  Project,
  PunchItem,
  Quote,
  RetexturePreview,
  RoomCondition,
  RoomConditionPhoto,
  AssistantConversation,
  BankTransaction,
  BankTxMatch,
  Review,
  SavedShop,
  Schedule,
  TransferRequest,
  WarrantyClaim,
} from './types.js';

export const MARKET_RECENT_MAX = 10;

/** Collection thuộc 1 dự án (subcollection trong Firestore). */
export interface ProjectScoped<T extends { id: string; projectId: string; createdAt: string }> {
  create(x: Omit<T, 'id' | 'createdAt'>): Promise<T>;
  get(id: string): Promise<T | undefined>;
  listByProject(projectId: string): Promise<T[]>;
  update(id: string, patch: Partial<T>): Promise<T>;
}

/** F1 [3]: mặc định trả 409 khi trạng thái đã đổi. Chuyển tự động có thể đọc lại bản mới. */
export interface StatusGuard<T extends { status: string }> {
  updateIfStatus(
    id: string,
    expected: T['status'],
    patch: Partial<Omit<T, 'id' | 'projectId' | 'createdAt' | 'rooms'>>,
    onConflict?: 'reject' | 'reload',
  ): Promise<T>;
}

/**
 * Repository chung. Service chỉ biết interface này, không biết là RAM hay Firestore.
 * Thêm collection mới: thêm nhóm hàm ở đây + cài ở memory-store và pg-store (+ migration).
 */
export interface Store {
  clients: {
    create(c: Omit<Client, 'id' | 'createdAt'>): Promise<Client>;
    get(id: string): Promise<Client | undefined>;
    listByContractor(contractorId: string): Promise<Client[]>;
    listByLinkedUid(uid: string): Promise<Client[]>;
    findByIdentity(contractorId: string, phone?: string, email?: string): Promise<Client | undefined>;
    update(id: string, patch: Partial<Client>): Promise<Client>;
    /** Chỉ xoá khách chưa gắn dự án nào (service kiểm). */
    remove(id: string): Promise<void>;
  };
  /** E7 [1]: lưu cuộc chat, tin bất biến và metadata tệp. */
  chatConversations: {
    get(id: string): Promise<ChatConversation | undefined>;
    getByClientId(clientId: string): Promise<ChatConversation | undefined>;
    create(c: Omit<ChatConversation, 'id' | 'createdAt'>): Promise<ChatConversation>;
    update(id: string, patch: Partial<ChatConversation>): Promise<ChatConversation>;
    listByContractor(contractorId: string): Promise<ChatConversation[]>;
    listByClientIds(clientIds: string[]): Promise<ChatConversation[]>;
  };
  chatMessages: {
    create(m: Omit<ChatMessage, 'id' | 'seq' | 'createdAt'>): Promise<ChatMessage>;
    get(id: string): Promise<ChatMessage | undefined>;
    findByClientMsgId(conversationId: string, senderUid: string, clientMsgId: string): Promise<ChatMessage | undefined>;
    page(conversationId: string, q: { before?: number; after?: number; limit: number }): Promise<ChatMessage[]>;
    countUnread(conversationId: string, readerUid: string, afterSeq: number): Promise<number>;
    last(conversationId: string): Promise<ChatMessage | undefined>;
  };
  chatAttachments: {
    create(a: Omit<ChatAttachment, 'id' | 'createdAt'>): Promise<ChatAttachment>;
    get(id: string): Promise<ChatAttachment | undefined>;
    listByMessageIds(ids: string[]): Promise<ChatAttachment[]>;
    setMessage(ids: string[], messageId: string): Promise<void>;
  };
  projects: StatusGuard<Project> & {
    create(p: Omit<Project, 'id' | 'createdAt'>): Promise<Project>;
    get(id: string): Promise<Project | undefined>;
    listByContractor(contractorId: string): Promise<Project[]>;
    listByClientUid(uid: string): Promise<Project[]>;
    update(id: string, patch: Partial<Project>): Promise<Project>;
  };
  invites: {
    create(i: Omit<Invite, 'id' | 'createdAt'>): Promise<Invite>;
    get(id: string): Promise<Invite | undefined>;
    listByProject(projectId: string): Promise<Invite[]>;
    listByIdentity(phone?: string, email?: string): Promise<Invite[]>;
    update(id: string, patch: Partial<Invite>): Promise<Invite>;
  };
  measurements: ProjectScoped<Measurement>;
  estimates: ProjectScoped<Estimate>;
  quotes: ProjectScoped<Quote> & StatusGuard<Quote>;
  milestones: ProjectScoped<Milestone> & StatusGuard<Milestone>;
  progressUpdates: ProjectScoped<ProgressUpdate>;
  /** F1 [6]: đọc có khoá trong transaction trước khi sửa. Ghi nguyên thay đổi một lần. */
  schedules: {
    get(projectId: string, lock?: boolean): Promise<Schedule | undefined>;
    locateTask(id: string): Promise<{ projectId: string; revision: number } | undefined>;
    save(next: Schedule, previous?: Schedule): Promise<void>;
  };
  changeOrders: ProjectScoped<ChangeOrder> & StatusGuard<ChangeOrder> & {
    /** G4 [2]: chỉ ghi nếu vẫn là nháp, tránh hai lần Xuất cùng tạo đợt thu. */
    updateDraft(id: string, patch: Partial<Omit<ChangeOrder, 'id' | 'projectId' | 'kind' | 'createdAt'>>): Promise<ChangeOrder>;
  };
  punchItems: ProjectScoped<PunchItem>;
  /** H4: đánh giá thợ (tối đa 1 / dự án). */
  reviews: ProjectScoped<Review> & { listByContractor(contractorId: string): Promise<Review[]> };
  /** C5: hội thoại trợ lý vật liệu. */
  assistantConversations: ProjectScoped<AssistantConversation>;
  /** H3: yêu cầu bảo hành. */
  warrantyClaims: ProjectScoped<WarrantyClaim>;
  /** C3: xem trước vật liệu. */
  previews: ProjectScoped<RetexturePreview>;
  /** B6: tình trạng khu vực (1 / khu vực) và ảnh đã đánh giá. */
  roomConditions: ProjectScoped<RoomCondition>;
  roomConditionPhotos: ProjectScoped<RoomConditionPhoto>;
  photos: ProjectScoped<Photo> & {
    findBySha(projectId: string, sha256: string): Promise<Photo | undefined>;
  };
  /**
   * Chạy fn trong 1 transaction: lỗi giữa chừng thì không ghi gì (Postgres).
   * Bản memory/file chỉ chạy fn, không rollback (dùng cho test/dev).
   */
  users: {
    get(uid: string): Promise<AppUser | undefined>;
    upsert(uid: string, data: Omit<AppUser, 'id' | 'createdAt' | 'updatedAt'>): Promise<AppUser>;
  };
  contractors: {
    get(uid: string): Promise<ContractorProfile | undefined>;
    /** Tạo hoặc cập nhật hồ sơ của uid. */
    upsert(uid: string, data: Omit<ContractorProfile, 'id' | 'createdAt' | 'updatedAt'>): Promise<ContractorProfile>;
  };
  /** C1: vật liệu thợ tự nhập. */
  contractorMaterials: {
    create(m: Omit<ContractorMaterial, 'id' | 'createdAt'>): Promise<ContractorMaterial>;
    get(id: string): Promise<ContractorMaterial | undefined>;
    listByContractor(contractorId: string): Promise<ContractorMaterial[]>;
    update(id: string, patch: Partial<ContractorMaterial>): Promise<ContractorMaterial>;
    remove(id: string): Promise<void>;
  };
  /** C6 [1]: lịch sử giá vật liệu thợ (xoá vật liệu → xoá lịch sử). */
  materialPriceHistory: {
    create(e: Omit<MaterialPriceEntry, 'id' | 'createdAt'>): Promise<MaterialPriceEntry>;
    listByMaterial(materialId: string): Promise<MaterialPriceEntry[]>;
  };
  /** C7: đại lý đã lưu của thợ (duy nhất theo contractorId + placeKey). */
  savedShops: {
    /** Chưa có (contractorId, placeKey) → tạo; có rồi → cập nhật bản chụp, giữ id + ghi chú cũ nếu không gửi. */
    upsert(s: Omit<SavedShop, 'id' | 'createdAt' | 'updatedAt'>): Promise<SavedShop>;
    get(id: string): Promise<SavedShop | undefined>;
    listByContractor(contractorId: string): Promise<SavedShop[]>;
    update(id: string, patch: Partial<SavedShop>): Promise<SavedShop>;
    remove(id: string): Promise<void>;
  };
  /** C8: từ khoá tìm gần đây ở Thị trường, tối đa MARKET_RECENT_MAX mỗi thợ, trùng thì đưa lên đầu. Không lưu giá. */
  marketSearches: {
    record(contractorId: string, query: string, searchedAt: string): Promise<void>;
    /** Mới nhất trước. */
    listRecent(contractorId: string): Promise<MarketSearch[]>;
  };
  /** Số 13: phiên nhập vật liệu từ file. */
  /** C6 [1]: thứ tự file ổn định trong từng phiên. */
  materialImportFiles: {
    create(file: Omit<MaterialImportFile, 'id' | 'createdAt'>): Promise<MaterialImportFile>;
    get(id: string): Promise<MaterialImportFile | undefined>;
    listByImport(importId: string): Promise<MaterialImportFile[]>;
    update(id: string, patch: Partial<MaterialImportFile>): Promise<MaterialImportFile>;
    remove(id: string): Promise<void>;
  };
  materialImports: {
    create(m: Omit<MaterialImport, 'id' | 'createdAt'>): Promise<MaterialImport>;
    get(id: string): Promise<MaterialImport | undefined>;
    listByContractor(contractorId: string): Promise<MaterialImport[]>;
    update(id: string, patch: Partial<MaterialImport>): Promise<MaterialImport>;
    /** C6 [7]: xoá phiên nhập dở (file của phiên xoá theo, ON DELETE CASCADE). */
    remove(id: string): Promise<void>;
  };
  /** G4: yêu cầu chuyển khoản VietQR. */
  transferRequests: {
    create(r: Omit<TransferRequest, 'id' | 'createdAt'>): Promise<TransferRequest>;
    get(id: string): Promise<TransferRequest | undefined>;
    findByCode(code: string): Promise<TransferRequest | undefined>;
    listByCreator(uid: string): Promise<TransferRequest[]>;
    update(id: string, patch: Partial<TransferRequest>): Promise<TransferRequest>;
  };
  /** G4: giao dịch ngân hàng từ webhook. */
  bankTransactions: {
    /** Ghi nếu chưa có (provider, providerTxId) và chưa có mã tham chiếu ngân hàng trùng (SePay); có rồi → bản cũ, created=false. */
    insertIfNew(t: Omit<BankTransaction, 'id' | 'createdAt'>): Promise<{ tx: BankTransaction; created: boolean }>;
    get(id: string): Promise<BankTransaction | undefined>;
    listByRequest(requestId: string): Promise<BankTransaction[]>;
    listByMatch(match: BankTxMatch): Promise<BankTransaction[]>;
    update(id: string, patch: Partial<BankTransaction>): Promise<BankTransaction>;
  };
  transaction<T>(fn: (s: Store) => Promise<T>): Promise<T>;
}

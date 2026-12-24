/** Mô hình dữ liệu: docs/02-architecture/data-model.md */
import type { Place } from '../geo/place.js';

/** E7 [1]: một cuộc chat cho một khách trong danh bạ của thợ. */
export interface ChatConversation {
  id: string;
  contractorId: string;
  clientId: string;
  contractorLastReadSeq: number;
  clientLastReadSeq: number;
  lastMessageSeq: number;
  lastMessageAt?: string;
  createdAt: string;
}

/** G4 [1]: thông tin thanh toán tại thời điểm gửi tin hệ thống. */
export type SystemPayload = {
  type: 'payment';
  projectId: string;
  projectName: string;
  changeOrderId?: string;
  label: string;
  title?: string;
  method: 'transfer' | 'cash';
  amountVnd: number;
  receivedVnd: number;
  totalVnd: number;
  remainingVnd: number;
  status: TransferRequestStatus;
  requestId: string;
  code: string;
  transactionAt: string;
  gateway?: string;
  referenceCode?: string;
  note?: string;
  location?: Pick<Place, 'lat' | 'lng' | 'addressText'>;
};

/** E7 [1]: tin đã lưu không sửa hoặc xoá. */
export interface ChatMessage {
  id: string;
  seq: number;
  conversationId: string;
  senderUid: string;
  senderRole: 'contractor' | 'client' | 'system';
  system?: SystemPayload;
  clientMsgId: string;
  text?: string;
  replyToId?: string;
  createdAt: string;
}

/** E7 [1]: metadata tệp chat, tách khỏi ảnh dự án. */
export interface ChatAttachment {
  id: string;
  conversationId: string;
  messageId?: string;
  uploadedBy: string;
  kind: 'image' | 'audio' | 'file';
  publicId: string;
  resourceType: 'image' | 'video' | 'raw';
  version: number;
  format: string;
  bytes: number;
  width?: number;
  height?: number;
  durationMs?: number;
  fileName?: string;
  mime?: string;
  sha256: string;
  createdAt: string;
}

export interface Client {
  id: string;
  contractorId: string;
  name: string;
  phoneE164?: string;
  emailLower?: string;
  linkedUid?: string;
  /** Danh bạ của thợ (như app cũ): địa chỉ, ghi chú. Thợ tự đặt, chỉ thợ đó thấy. */
  address?: string;
  note?: string;
  createdAt: string;
  updatedAt?: string;
}

export type ProjectStatus =
  | 'surveying'
  | 'quoted'
  | 'contracted'
  | 'in_progress'
  | 'acceptance'
  | 'warranty'
  | 'closed'
  | 'cancelled';

/** F1 [3]: ngày khách đồng ý tách khỏi người và thời điểm thực hiện trên hệ thống. */
export interface OnBehalf {
  confirmedOn: string;
  confirmedBy: string;
  confirmedAt: string;
  note?: string;
  photoIds?: string[];
}

export interface Project {
  id: string;
  contractorId: string;
  clientId: string;
  clientUid?: string;
  name: string;
  address: string;
  /** Vị trí công trình trên bản đồ (kiểu địa điểm dùng chung, ADR-0008). */
  location?: Place;
  region: string;
  regionSource: 'address' | 'manual';
  status: ProjectStatus;
  rooms: Room[];
  /** Có khi báo giá được duyệt (E5). Cộng phát sinh do estimator tính (F3). */
  contract?: {
    quoteId: string;
    /** Giá trị lúc ký. */
    amountVnd: number;
    signedAt: string;
    /** Σ phát sinh đã duyệt và giá trị hiện tại, do estimator /contract/value tính. */
    changeOrdersVnd?: number;
    totalVnd?: number;
  };
  progress?: ProgressState;
  /** H1/H3: khách nhận bàn giao → bảo hành tới warrantyUntil. */
  handedOverAt?: string;
  handoverOnBehalf?: OnBehalf;
  warrantyUntil?: string;
  closedAt?: string;
  createdAt: string;
}

export type InviteStatus = 'pending' | 'accepted' | 'declined' | 'revoked';

export interface Invite {
  id: string;
  projectId: string;
  contractorId: string;
  clientId: string;
  phoneE164?: string;
  emailLower?: string;
  status: InviteStatus;
  createdAt: string;
  respondedAt?: string;
}

/** Loại khu vực (UI gọi là "Khu vực", model vẫn là room: docs/00-overview/glossary.md). */
export const ROOM_KINDS = ['bedroom', 'living', 'kitchen', 'wc', 'balcony', 'corridor', 'stairs', 'other'] as const;
export type RoomKind = (typeof ROOM_KINDS)[number];

export interface Room {
  id: string;
  name: string;
  kind: RoomKind;
  /** Số đo ĐÃ XÁC NHẬN đang dùng để dự toán (bản mới nhất). */
  measurementId?: string;
}

/** Khối lượng/kích thước: chuỗi decimal, không float (data-model.md). */
export interface Opening {
  name: string;
  widthM: string;
  heightM: string;
  count: number;
}

/** Diện tích do estimator tính (/geometry/areas), gateway chỉ lưu. */
export interface RoomAreas {
  floorM2: string;
  ceilingM2: string;
  perimeterM: string;
  wallGrossM2: string;
  openingsM2: string;
  wallNetM2: string;
}

export type MeasurementStatus = 'processing' | 'awaiting_confirmation' | 'confirmed' | 'failed';

export interface Measurement {
  id: string;
  projectId: string;
  roomId: string;
  status: MeasurementStatus;
  source: 'photo' | 'manual';
  lengthM?: string;
  widthM?: string;
  heightM?: string;
  /** Ảnh đã dùng để đo (bảng photos). */
  photoIds?: string[];
  /** Kết quả AI gốc, giữ lại để so với số thợ sửa (human-in-the-loop, AGENTS.md luật 5). */
  aiResult?: { lengthM: string; widthM: string; heightM: string; errorPct: number; mode: string; scaleHow?: string | null };
  notes: string[];
  openings: Opening[];
  areas?: RoomAreas;
  error?: string;
  createdBy: string;
  confirmedBy?: string;
  confirmedAt?: string;
  createdAt: string;
}

export type Surface = 'floor' | 'wall' | 'ceiling';
/** C2 [2.3]: other chỉ dành cho việc nhập tay, không phải bề mặt ảnh hay chat. */
export type WorkSurface = Surface | 'other';

export interface Money3 {
  min: number;
  median: number;
  max: number;
}

/** Thợ ghi đè đơn giá 1 tài nguyên (vd. gạch khách chọn), bắt buộc có lý do. */
export interface PriceOverride extends Money3 {
  reason: string;
}

export interface EstimateItem {
  roomId?: string;
  surface: WorkSurface;
  quantitySource?: 'measured' | 'manual';
  work: string;
  priceOverrides: Record<string, PriceOverride>;
  /** C1: tài nguyên → vật liệu đã chọn (bản cũ không có). */
  materials?: Record<string, { materialId: string } | { contractorMaterialId: string }>;
}

/** D2 [2.3]: thông tin nội bộ cho thợ, có thể thiếu ở dự toán cũ. */
export interface EstimatedResource {
  id: string;
  name: string;
  lines: string[];
  unit: string;
  unitPrice: number;
}

/** D2 [2.3]: kết quả /quote/calc (đã camelCase). Tiền do estimator tính. */
export interface CalcResult {
  region: string;
  period: string;
  estimatedResources?: EstimatedResource[];
  lines: {
    room: string;
    surface: WorkSurface;
    work: string;
    normCode: string;
    normName: string;
    /** Tên công việc hiển thị (nhãn catalog); bản cũ không có. */
    label?: string;
    quantity: string;
    unit: string;
    resources: {
      id: string;
      priceBasis?: 'published' | 'borrowed' | 'nearest' | 'computed' | 'reference' | 'estimated' | 'provisional' | 'catalog' | 'contractor';
      borrowedFrom?: string | null;
      priceNote?: string | null;
      [key: string]: unknown;
    }[];
    directCost: Money3;
  }[];
  totals: { direct: Money3; overhead: Money3; profit: Money3; preTax: Money3; vat: Money3; total: Money3 };
  markup: { overheadPct: string; profitPct: string; vatPct: string };
  stalePrices: boolean;
  warnings: string[];
}

/** C2 + D2: dự toán = lựa chọn công việc theo phòng/bề mặt + kết quả estimator tại thời điểm tính. */
export interface Estimate {
  id: string;
  projectId: string;
  /** C4: tên phương án (vd. Cơ bản, Cao cấp) để so sánh. */
  name?: string;
  items: (EstimateItem & { roomName: string; quantity: string; measurementId?: string })[];
  markup: { overheadPct: number; profitPct: number; vatPct: number };
  result: CalcResult;
  createdBy: string;
  createdAt: string;
}

export type QuoteStatus =
  | 'draft'
  | 'sent'
  | 'approved'
  | 'rejected'
  | 'revision_requested'
  | 'expired'
  | 'superseded';

export type PriceTier = 'min' | 'median' | 'max';

/** Mốc kích hoạt đợt thanh toán. */
export type MilestoneTrigger =
  | { type: 'signing' }
  | { type: 'progress'; percent: number }
  | { type: 'status'; status: ProjectStatus };

export interface PaymentPlanItem {
  name: string;
  percent: number;
  trigger: MilestoneTrigger;
  /** Đợt giữ lại bảo hành (G3). */
  retention?: boolean;
}

/** F1 [6]: gợi ý trong điều khoản, tách khỏi lịch thi công đã lưu. */
export interface ScheduleOptions {
  workers: number;
  workSunday: boolean;
  order?: string[];
  days?: Record<string, number>;
  workersByRef?: Record<string, number>;
  freeTasks: { id: string; name: string; kind: 'work' | 'wait'; days: number }[];
}

/** F1 [6]: không sao chép % hoặc tình trạng vào lịch. */
export interface ScheduleTask {
  id: string;
  scheduleId: string;
  ref: string;
  kind: 'line' | 'free' | 'change_order';
  lineIndex?: number;
  changeOrderId?: string;
  name: string;
  start: string;
  end: string;
  workers: number;
  laborCong?: string;
  basis: 'norm' | 'default' | 'manual';
  dayKind: 'work' | 'wait';
  doneAt?: string;
  sort: number;
  createdAt: string;
}

/** F1 [6]: mỗi dự án có tối đa một lịch. */
export interface Schedule {
  id: string;
  projectId: string;
  quoteId: string;
  workSunday: boolean;
  workers: number;
  createdBy: string;
  createdAt: string;
  revision: number;
  tasks: ScheduleTask[];
}

export interface QuoteTerms {
  schedule?: ScheduleOptions;
  paymentPlan: PaymentPlanItem[];
  warrantyMonths: number;
  validDays: number;
  exclusions: string;
  notes: string;
  /** Như Proposal của app cũ: tên báo giá, lời giới thiệu, thời gian thi công dự kiến (YYYY-MM-DD, '' = chưa định). */
  title: string;
  intro: string;
  startDate: string;
  endDate: string;
}

/** C1: sản phẩm đã chọn của 1 hạng mục, in lên báo giá cho khách (không có đơn giá nhập của thợ). */
export interface QuoteLineMaterial {
  resourceId: string;
  name: string;
  brand?: string | null;
  spec?: string | null;
  sizeLabel?: string | null;
  category?: string;
  source: string;
  custom: boolean;
  verified: boolean;
}

export interface QuoteLine {
  room: string;
  surface: WorkSurface;
  work: string;
  normCode: string;
  normName: string;
  label?: string;
  quantity: string;
  unit: string;
  materials?: QuoteLineMaterial[];
}

/** E1/E3/E5. Sau approved là BẤT BIẾN (snapshotHash), sửa = version mới, sau ký = phát sinh. */
export interface Quote {
  id: string;
  projectId: string;
  version: number;
  status: QuoteStatus;
  estimateId: string;
  priceTier: PriceTier;
  lines: QuoteLine[];
  totals: CalcResult['totals'];
  warnings: string[];
  terms: QuoteTerms;
  /** Giá trị hợp đồng = totals.total[priceTier] (chọn, không tính). */
  amountVnd: number;
  sentAt?: string;
  validUntil?: string;
  respondedAt?: string;
  clientNote?: string;
  approvedAt?: string;
  approvedBy?: string;
  onBehalf?: OnBehalf;
  revisedBy?: 'contractor';
  snapshotHash?: string;
  /** Bản trước (khi tạo bằng "sửa lại"). */
  previousId?: string;
  createdBy: string;
  createdAt: string;
}

/** waived: đợt chưa trả bị trừ hết bởi phát sinh giảm (F3), không thu nữa. */
export type MilestoneStatus = 'upcoming' | 'due' | 'overdue' | 'client_paid' | 'confirmed' | 'waived';

/** F3: 1 lần phát sinh giảm trừ vào đợt (amountVnd âm). */
export interface MilestoneAdjustment {
  changeOrderId: string;
  changeOrderSeq: number;
  amountVnd: number;
  at: string;
}

/** G1–G3: đợt thanh toán sinh từ điều khoản báo giá đã duyệt. Số tiền do estimator chia. */
export interface Milestone {
  id: string;
  onBehalf?: OnBehalf;
  projectId: string;
  quoteId?: string;
  /** Đợt của phát sinh (F3) thay vì của hợp đồng gốc. */
  changeOrderId?: string;
  seq: number;
  name: string;
  percent?: number;
  amountVnd: number;
  /** Số tiền lúc sinh đợt, trước khi trừ phát sinh giảm (chỉ có khi đã bị trừ). */
  originalAmountVnd?: number;
  adjustments?: MilestoneAdjustment[];
  trigger: MilestoneTrigger;
  retention?: boolean;
  status: MilestoneStatus;
  dueAt?: string;
  paidAt?: string;
  paidNote?: string;
  /** Ảnh chuyển khoản (G2): id ảnh dự án kind 'payment' (Cloudinary). */
  proofPhotoIds: string[];
  /** Bản cũ lưu chuỗi trước khi có Cloudinary. Chỉ đọc. */
  legacyProofPhotos?: string[];
  confirmedAt?: string;
  createdAt: string;
}

/** F1: % hoàn thành theo từng dòng báo giá đã duyệt (index theo quote.lines). */
export interface ProgressState {
  lines: { index: number; percent: number }[];
  overallPct: string;
  updatedAt: string;
}

/** F1 [1]: nhãn ảnh thuộc một lần ghi nhật ký. */
export interface ProgressPhotoTag {
  photoId: string;
  lineIndex?: number;
  taskId?: string;
  stage: 'before' | 'during' | 'after';
}

/** F1 [1]: bản cũ có thể thiếu ngày làm, số thợ và nhãn ảnh. */
export interface ProgressUpdate {
  id: string;
  projectId: string;
  workDate?: string;
  workers?: number;
  photoTags?: ProgressPhotoTag[];
  changes: { index: number; percent: number }[];
  overallPct: string;
  note?: string;
  /** Ảnh tiến độ: id ảnh dự án (kind 'progress', Cloudinary, ADR-0007). */
  photoIds: string[];
  /** Bản cũ lưu chuỗi (URL / data URL) trước khi có Cloudinary. Chỉ đọc. */
  legacyPhotos?: string[];
  createdBy: string;
  createdAt: string;
}
export type ChangeOrderStatus = 'draft' | 'sent' | 'approved' | 'rejected' | 'cancelled';

export interface ChangeOrderLine {
  changeType: 'add' | 'remove';
  roomId?: string;
  room: string;
  surface: WorkSurface;
  work: string;
  quantity: string;
  priceOverrides: Record<string, PriceOverride>;
}

/** F3, G4 [1]: phát sinh sau ký theo hạng mục hoặc nhập số tiền. Chỉ approved cộng vào HĐ. */
export interface ChangeOrder {
  id: string;
  onBehalf?: OnBehalf;
  projectId: string;
  seq: number;
  status: ChangeOrderStatus;
  kind: 'items' | 'manual';
  title?: string;
  reason: string;
  lines: ChangeOrderLine[];
  /** Ảnh hiện trạng kèm phát sinh: id ảnh dự án kind 'survey' | 'progress' (Cloudinary). */
  photoIds: string[];
  /** Bản cũ lưu chuỗi trước khi có Cloudinary. Chỉ đọc. */
  legacyPhotos?: string[];
  delta: Money3;
  /** Chênh lệch theo mức giá hợp đồng (items) hoặc số tiền thợ nhập (manual). */
  deltaVnd: number;
  warnings: string[];
  /** F3 phát sinh giảm đã duyệt: đã trừ vào đợt nào; refundVnd = phần thợ phải hoàn (các đợt chưa trả không đủ). */
  deduction?: {
    appliedVnd: number;
    refundVnd: number;
    milestones: { milestoneId: string; seq: number; amountVnd: number }[];
  };
  sentAt?: string;
  respondedAt?: string;
  exportedAt?: string;
  transferRequestId?: string;
  clientNote?: string;
  createdBy: string;
  createdAt: string;
}
export type PunchStatus = 'open' | 'fixed' | 'closed';

/** H1: lỗi khách ghi khi nghiệm thu; thợ sửa; khách đóng hoặc mở lại. */
export interface PunchItem {
  id: string;
  projectId: string;
  seq: number;
  status: PunchStatus;
  note: string;
  location?: string;
  /** Ảnh lỗi (khách chụp) và ảnh đã sửa (thợ): id ảnh dự án kind 'handover' (Cloudinary). */
  photoId?: string;
  fixNote?: string;
  fixPhotoId?: string;
  /** Bản cũ lưu chuỗi trước khi có Cloudinary. Chỉ đọc. */
  legacyPhoto?: string;
  legacyFixPhoto?: string;
  fixedAt?: string;
  closedAt?: string;
  reopenCount: number;
  createdBy: string;
  createdAt: string;
}
/** preview: ảnh trước/sau của xem trước vật liệu (C3), do hệ thống tạo, không ai tải lên trực tiếp. */
/** payment: ảnh chuyển khoản (G2, khách hoặc thợ tải). */
export type PhotoKind = 'measure' | 'survey' | 'progress' | 'handover' | 'preview' | 'payment';

/** Ảnh lưu ở Cloudinary (ADR-0007); ở đây chỉ metadata. Trùng nội dung (sha256) trong 1 dự án = 1 ảnh. */
export interface Photo {
  id: string;
  projectId: string;
  roomId?: string;
  kind: PhotoKind;
  publicId: string;
  version: number;
  width?: number;
  height?: number;
  bytes: number;
  format: string;
  sha256: string;
  uploadedBy: string;
  takenAt?: string;
  hasMarker?: boolean;
  createdAt: string;
}

/** A2: hồ sơ thợ (in lên báo giá, hợp đồng). id = uid tài khoản thợ. */
export interface ContractorProfile {
  id: string;
  displayName: string;
  phoneE164?: string;
  emailLower?: string;
  companyName?: string;
  address?: string;
  /** Vị trí văn phòng / xưởng (cùng bộ chọn địa điểm với dự án). */
  officeLocation?: Place;
  taxCode?: string;
  /** Khu vực giá mặc định (region của bảng giá estimator): dự án mới lấy khu vực này nếu không chọn. */
  priceRegion?: string;
  /** Chuyên môn (mã trong CONTRACTOR_SPECIALTIES): hiện trên thẻ thợ cho khách. */
  specialties?: string[];
  /** Logo trên Cloudinary (ADR-0007). */
  logo?: { publicId: string; version: number; format: string };
  createdAt: string;
  updatedAt: string;
}

/**
 * C1: vật liệu thợ tự nhập (giá đại lý, hàng tồn…). Dùng khi lập dự toán như sản phẩm trong catalog;
 * estimator tính tiền, báo giá ghi "Giá thợ nhập". Đơn vị = đơn vị của nhóm (server đặt, không lấy từ app).
 */
/**
 * C7: đại lý / cửa hàng thợ đã lưu từ kết quả tìm (bản chụp lúc lưu): mở lại không tốn lượt Serper, chọn nhanh
 * làm "Nhà cung cấp" khi thêm vật liệu. Mỗi thợ lưu 1 cửa hàng 1 lần (placeKey), lưu lại = cập nhật bản chụp.
 */
export interface SavedShop {
  id: string;
  contractorId: string;
  /** Nguồn dữ liệu (serper) + khoá cửa hàng của nguồn đó (placeId Google / cid:… / name:…). */
  provider: string;
  placeKey: string;
  cid?: string;
  name: string;
  address: string;
  lat: number;
  lng: number;
  phone?: string;
  website?: string;
  category?: string;
  /** Sao / lượt đánh giá Google lúc lưu. */
  rating?: number;
  ratingCount: number;
  /** Giờ mở cửa nguyên văn Google lúc lưu (migration 0024). */
  openingHours?: Record<string, string>;
  /** Ghi chú riêng của thợ (vd. "anh Hùng, chiết khấu 5%"). */
  note?: string;
  createdAt: string;
  updatedAt?: string;
}

/** C8: từ khoá thợ đã tìm ở Thị trường. Không lưu giá. */
export interface MarketSearch {
  id: string;
  contractorId: string;
  query: string;
  searchedAt: string;
}

export interface ContractorMaterial {
  id: string;
  contractorId: string;
  categoryId: string;
  name: string;
  brand?: string;
  spec?: string;
  unit: string;
  /** đ/đơn vị, chưa VAT. */
  unitPriceVnd: number;
  /** Nguồn giá: "báo giá đại lý X ngày …". */
  note?: string;
  /** Ảnh sản phẩm trên Cloudinary (ADR-0007). */
  photo?: { publicId: string; version: number; format: string };
  /** Số 12: thuộc tính thêm (trống = không có). */
  code?: string;
  color?: string;
  origin?: string;
  supplier?: string;
  /** Ngày báo giá YYYY-MM-DD. */
  quotedAt?: string;
  /** Giá từ đâu: thợ nhập tay | ô trong file import | thợ nói trong chat AI | tham khảo Sở XD (priceRef = mã). */
  priceSource?: MaterialPriceSource;
  priceRef?: string;
  /** Vật liệu vào bằng cách nào + lô import (số 13). */
  source?: 'manual' | 'template' | 'ai' | 'market';
  importBatchId?: string;
  createdAt: string;
  updatedAt?: string;
}

export type MaterialPriceSource = 'manual' | 'document' | 'user' | 'catalog';

/** C6 [1]: 1 mốc giá của vật liệu thợ (ghi mỗi khi giá đổi: tay, nhập file, thêm từ Sở XD). */
export interface MaterialPriceEntry {
  id: string;
  contractorId: string;
  materialId: string;
  unitPriceVnd: number;
  priceSource: MaterialPriceSource;
  priceRef?: string;
  quotedAt?: string;
  supplier?: string;
  /** Giá vào bằng cách nào. */
  via: 'manual' | 'template' | 'ai' | 'catalog' | 'market';
  importBatchId?: string;
  createdAt: string;
}

/** Một dòng vật liệu chuẩn bị nhập (estimator đã chuẩn hoá + kiểm). */
export interface ImportRow {
  ref: string;
  name?: string;
  categoryId?: string;
  unit?: string;
  unitPriceVnd?: number;
  priceSource?: MaterialPriceSource;
  priceRef?: string;
  code?: string;
  brand?: string;
  spec?: string;
  color?: string;
  origin?: string;
  supplier?: string;
  quotedAt?: string;
  note?: string;
  aiFilled: string[];
  issues: string[];
  notes: string[];
  ok: boolean;
}

export interface ImportMessage {
  role: 'user' | 'assistant';
  text: string;
  at: string;
  questions?: { id: string; text: string; options: string[] }[];
  /** Phần AI trả bị hệ thống loại (hiện cho người dùng biết). */
  dropped?: string[];
}

/** C6 [1]: file của phiên nhập. File cũ chỉ có bảng đã đọc, không có bản gốc trên Cloudinary. */
export interface MaterialImportFile {
  id: string;
  importId: string;
  position: number;
  name: string;
  mime?: string;
  sizeBytes?: number;
  storageUrl?: string;
  storagePublicId?: string;
  thumbnailUrl?: string;
  status: 'uploaded' | 'extracting' | 'ready' | 'failed';
  error?: string;
  document?: MaterialImport['document'];
  createdAt: string;
}

/** Số 13: 1 lần nhập vật liệu từ file (theo mẫu hoặc qua AI). Nhập xong → status committed + batch. */
export interface MaterialImport {
  id: string;
  contractorId: string;
  mode: 'template' | 'ai';
  filename: string;
  fileSha256: string;
  status: 'open' | 'committed';
  /** Bảng thô đã đọc từ file (qua AI). */
  document?: { kind: string; sheets: { name: string; rows: string[][] }[]; truncated: boolean } | null;
  messages: ImportMessage[];
  /** Trạng thái AI (cách ghép cột / ô sửa / dòng bỏ), dạng snake_case như API Python. */
  aiState?: { mappings: unknown[]; patches: unknown[]; excluded: string[] };
  ready: boolean;
  rows: ImportRow[];
  /** Lỗi định dạng (theo mẫu): dòng / cột / thông điệp. */
  errors: { sheet?: string; row?: number; column?: string; message: string }[];
  promptVersion?: string;
  model?: string;
  batchId?: string;
  committedAt?: string;
  result?: { created: number; updated: number };
  createdAt: string;
  updatedAt?: string;
}

/** Tài khoản đăng nhập thật (Firebase): id = uid Firebase. Vai trò do người dùng chọn 1 lần, server giữ. */
export interface AppUser {
  id: string;
  role: 'contractor' | 'client';
  phoneE164?: string;
  emailLower?: string;
  displayName?: string;
  /** Khách tự khai (hồ sơ của chính khách): địa chỉ. Tên thật dùng displayName. */
  address?: string;
  createdAt: string;
  updatedAt: string;
}

export type PreviewStatus = 'processing' | 'done' | 'failed';

/** Mã mẫu bề mặt (data/textures) cho từng bề mặt; ít nhất 1. */
export interface PreviewSurfaces {
  floor?: string;
  wall?: string;
  ceiling?: string;
}

/**
 * C3: xem trước vật liệu trên 1 ảnh phòng (retexture ở vision). Job nền: processing → done | failed.
 * Ảnh trước/sau lưu Cloudinary như ảnh dự án (kind 'preview'). Chỉ để xem: không đổi dự toán/báo giá.
 */
export interface RetexturePreview {
  id: string;
  projectId: string;
  roomId?: string;
  sourcePhotoId: string;
  surfaces: PreviewSurfaces;
  status: PreviewStatus;
  beforePhotoId?: string;
  afterPhotoId?: string;
  /** % diện tích ảnh đã dán theo bề mặt (vision trả). */
  applied: { surface: Surface; textureId: string; coveragePct: number }[];
  notes: string[];
  mode?: string;
  error?: string;
  createdBy: string;
  createdAt: string;
  finishedAt?: string;
}

export type WarrantyStatus = 'open' | 'accepted' | 'rejected' | 'resolved' | 'closed';

/**
 * H3: khách báo lỗi trong hạn bảo hành → thợ nhận (hẹn ngày) hoặc từ chối (có lý do) → thợ báo đã xử lý
 * → khách xác nhận đạt (closed) hoặc chưa đạt (về accepted). Ảnh: id ảnh dự án kind 'handover'.
 */
export interface WarrantyClaim {
  id: string;
  projectId: string;
  seq: number;
  status: WarrantyStatus;
  note: string;
  location?: string;
  photoId?: string;
  visitAt?: string;
  contractorNote?: string;
  resolveNote?: string;
  resolvePhotoId?: string;
  rejectReason?: string;
  reopenCount: number;
  resolvedAt?: string;
  closedAt?: string;
  createdBy: string;
  createdAt: string;
}

/** H4: khách đánh giá thợ sau bàn giao (1 đánh giá / dự án, sửa được); thợ trả lời 1 lần. Sao 1–5. */
export interface Review {
  id: string;
  projectId: string;
  contractorId: string;
  clientUid: string;
  rating: number;
  quality?: number;
  punctuality?: number;
  communication?: number;
  comment?: string;
  reply?: string;
  repliedAt?: string;
  updatedAt?: string;
  createdAt: string;
}

export type AssistantStage = 'gather' | 'review' | 'offer_image' | 'done';

/** C5: 1 dòng vật liệu đề xuất (khu vực · bề mặt · công việc · tài nguyên định mức → sản phẩm). Không có tiền. */
export interface ProposalItem {
  categoryId?: string;
  roomId: string;
  surface: Surface;
  work: string;
  resourceId: string;
  /** Sản phẩm catalog HOẶC vật liệu thợ tự nhập. */
  materialId?: string;
  contractorMaterialId?: string;
  reason?: string;
  alternatives?: string[];
  /** Thợ tự sửa trên giao diện: AI không được ghi đè. */
  editedByUser?: boolean;
}

/** C5 [4]: dữ liệu đã kiểm tra, không lưu URL ký hay bytes trong JSONB của hội thoại. */
export interface RoomInspection {
  isRoom: boolean;
  roomKind: string | null;
  furniture: string[];
  visibleSurfaces: Surface[];
}
export interface RoomChange {
  target: Surface | 'furniture' | 'lighting' | 'other_room_part';
  action: 'change' | 'remove' | 'keep' | 'add_back';
  object?: string | null;
  value?: string | null;
}
export interface RetextureSetup {
  type: 'retexture_setup';
  rooms: { roomId: string; name: string; photoIds: string[]; surfaces: Surface[] }[];
  photoId?: string;
  inspect?: RoomInspection;
}
export interface RetextureImage {
  type: 'image';
  status: 'generating' | 'done' | 'failed';
  sourcePhotoId: string;
  baseImagePhotoId?: string;
  inspect: RoomInspection;
  surfaces?: Surface[];
  furniture?: { mode: 'keep_all' | 'keep_some' | 'remove_all'; keep: string[] };
  changes?: RoomChange[];
  photoId?: string;
  caption?: string;
  placeholder?: boolean;
  promptVersion?: string;
  error?: string;
}

/** Phần nội dung 1 tin nhắn của trợ lý (theo kiểu tin nhắn app cũ: text / inquiry / …). */
export type AssistantContent =
  | { type: 'text'; text: string }
  | { type: 'inquiry'; questions: { id: string; text: string; options: string[] }[] }
  | { type: 'materials'; items: ProposalItem[]; dropped: string[] }
  | { type: 'image_offer'; options: string[] }
  | { type: 'image'; status?: undefined; photoId: string; caption: string; placeholder: boolean }
  | RetextureSetup
  | RetextureImage
  | { type: 'retexture_edit_confirm'; changes: RoomChange[]; summary: string; baseImagePhotoId: string; baseMessageId: string }
  | { type: 'observation'; text: string };

export interface AssistantMessage {
  id: string;
  role: 'user' | 'assistant';
  at: string;
  text?: string;
  photoId?: string;
  event?: string;
  contents?: AssistantContent[];
  promptVersion?: string;
  model?: string;
}

/**
 * C5: hội thoại gợi ý vật liệu của thợ trong dự án. proposal = danh sách hiện tại (AI đề xuất + thợ sửa).
 * finalized: thợ chốt gửi khách → khách xem được (chỉ đọc).
 */
export interface AssistantConversation {
  id: string;
  projectId: string;
  createdBy: string;
  title?: string;
  status: 'active' | 'finalized';
  stage: AssistantStage;
  messages: AssistantMessage[];
  proposal: ProposalItem[];
  imagePhotoId?: string;
  finalizedAt?: string;
  updatedAt?: string;
  createdAt: string;
}

// ----------------------------------------------------------------------------- G4 chuyển khoản VietQR

/** Tài khoản nhận tiền (của thợ). Hiện đọc từ .env; sau này lấy từ hồ sơ thợ. */
export interface BankAccount {
  /** Mã BIN ngân hàng 6 số theo NAPAS, vd. 970422 (MB). */
  bin: string;
  accountNo: string;
  /** Tên chủ tài khoản, IN HOA không dấu như trên app ngân hàng. */
  accountName: string;
  /** Tên hiển thị, vd. "MB Bank". */
  bankName?: string;
}

/** docs/01-requirements/state-machines.md#yêu-cầu-chuyển-khoản-transfer_request */
export type TransferRequestStatus = 'pending' | 'partial' | 'paid' | 'cancelled';

/** Chuyển dư: đơn vẫn 'paid', phần thừa ghi sổ để thợ xử lý (hoàn lại / trừ vào lần thanh toán sau). */
export interface Overpayment {
  status: 'open' | 'refunded' | 'credited';
  /** Số tiền thừa lúc thợ xử lý; khách chuyển thêm sau đó → mở lại. */
  amountVnd: number;
  note?: string;
  resolvedAt?: string;
  resolvedBy?: string;
}

/** G4: thợ yêu cầu khách chuyển khoản 1 số tiền; khách quét VietQR; webhook ngân hàng tự đối soát. */
export interface TransferRequest {
  id: string;
  createdAt: string;
  updatedAt?: string;
  /** uid thợ tạo yêu cầu. */
  createdBy: string;
  /** Sau này gắn dự án / đợt thanh toán; bản test để trống. */
  projectId?: string;
  milestoneId?: string;
  /** Mã thanh toán duy nhất = nội dung chuyển khoản, vd. HD7K2Q9X. */
  code: string;
  amountVnd: number;
  description: string;
  bank: BankAccount;
  /** Chuỗi VietQR (EMVCo) đã gồm số tiền + nội dung; app tự vẽ QR từ chuỗi này. Chuyển thiếu → QR mới cho phần còn thiếu. */
  qrPayload: string;
  /** Số tiền nằm trong QR hiện tại (= amountVnd, hoặc phần còn thiếu khi 'partial'). */
  qrAmountVnd: number;
  status: TransferRequestStatus;
  receivedVnd: number;
  remainingVnd: number;
  overVnd: number;
  overpayment?: Overpayment;
  paidAt?: string;
  cancelledAt?: string;
}

export type BankTxProvider = 'sepay' | 'simulator' | 'cash';
/** matched: khớp yêu cầu | unmatched: tiền vào nhưng không khớp mã (thợ gán tay) | ignored: tiền ra / sai tài khoản. */
export type BankTxMatch = 'matched' | 'unmatched' | 'ignored';

/** G4 [1]: giao dịch ngân hàng hoặc tiền mặt, duy nhất theo (provider, providerTxId). */
export interface BankTransaction {
  id: string;
  createdAt: string;
  provider: BankTxProvider;
  providerTxId: string;
  /** Tên ngân hàng hoặc "Tiền mặt". */
  gateway: string;
  accountNumber: string;
  direction: 'in' | 'out';
  amountVnd: number;
  content: string;
  referenceCode?: string;
  /** Thời điểm ghi nhận giao dịch (ISO). */
  transactionAt: string;
  /** Mã thanh toán tìm được trong nội dung. */
  code?: string;
  requestId?: string;
  match: BankTxMatch;
  note?: string;
  proof?: { photoIds: string[]; note?: string; recordedBy: string; location?: Place };
  /** Payload gốc để tra soát. */
  raw: unknown;
}

// ----------------------------------------------------------------------------- B6 tình trạng phòng
/** 1 vùng / cả ảnh mà model đánh giá tường (vision /wall-condition, đã đổi camelCase). */
export interface WallClassProb {
  label: string;
  labelVi: string;
  p: number;
}
export interface WallTile {
  row: number;
  col: number;
  /** [x0, y0, x1, y1] tỉ lệ 0..1 theo ảnh đã xoay EXIF. */
  box: number[];
  label: string;
  labelVi: string;
  confidence: number;
  uncertain: boolean;
}
export interface WallFinding {
  label: string;
  labelVi: string;
  maxConfidence: number;
  wholeImage: boolean;
  /** Các ô [hàng, cột] thấy lỗi này. */
  tiles: number[][];
}
export interface WallAssessment {
  mode: string;
  model: string | null;
  width: number;
  height: number;
  grid: number;
  overall: WallClassProb[];
  overallUncertain: boolean;
  tiles: WallTile[];
  findings: WallFinding[];
  notes: string[];
}

/**
 * B6: tình trạng 1 khu vực (1 bản ghi / khu vực). Lỗi gộp từ các ảnh, tick lưu theo loại lỗi.
 * AI dự toán chỉ đọc khi đã xác nhận (confirmedAt) và chỉ lỗi còn tick. docs/01-requirements/features/b6-room-condition.md
 */
export interface RoomCondition {
  id: string;
  projectId: string;
  roomId: string;
  /** Loại lỗi thợ đã bỏ tick (mặc định mọi lỗi đều tick). */
  uncheckedLabels: string[];
  /** null = chưa xác nhận / có ảnh mới sau lần xác nhận trước. */
  confirmedAt?: string | null;
  confirmedBy?: string | null;
  createdAt: string;
  updatedAt?: string;
}

export type RoomConditionPhotoStatus = 'processing' | 'done' | 'failed';

/** B6: 1 ảnh khảo sát đưa vào đánh giá. Ảnh là ảnh dự án kind 'survey' (ADR-0007). */
export interface RoomConditionPhoto {
  id: string;
  projectId: string;
  roomId: string;
  conditionId: string;
  photoId: string;
  /** Lượt thêm ảnh: % tiến độ tính trên lượt mới nhất. */
  batchId: string;
  status: RoomConditionPhotoStatus;
  result?: WallAssessment;
  model?: string;
  error?: string | null;
  /** Thợ bỏ ảnh: không tính vào lỗi / AI, giữ bản ghi để truy vết. */
  removedAt?: string | null;
  createdBy: string;
  createdAt: string;
  startedAt?: string | null;
  finishedAt?: string | null;
}

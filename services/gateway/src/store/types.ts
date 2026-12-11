/** Mô hình dữ liệu: docs/02-architecture/data-model.md */

export interface Client {
  id: string;
  contractorId: string;
  name: string;
  phoneE164?: string;
  emailLower?: string;
  linkedUid?: string;
  createdAt: string;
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

export interface Project {
  id: string;
  contractorId: string;
  clientId: string;
  clientUid?: string;
  name: string;
  address: string;
  region: string;
  status: ProjectStatus;
  rooms: Room[];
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

export interface Room {
  id: string;
  name: string;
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

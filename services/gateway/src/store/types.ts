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
  rooms: { id: string; name: string }[];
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

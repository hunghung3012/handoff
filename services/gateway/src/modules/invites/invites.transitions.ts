import type { Transitions } from '../../shared/state-machine.js';
import type { InviteStatus } from '../../store/types.js';

/** docs/01-requirements/state-machines.md#lời-mời-invite */
export const INVITE_TRANSITIONS: Transitions<InviteStatus> = {
  pending: ['accepted', 'declined', 'revoked'],
  declined: ['pending'],
  revoked: ['pending'],
};

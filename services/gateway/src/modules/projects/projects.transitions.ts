import type { Deps } from '../../deps.js';
import { assertTransition, type Transitions } from '../../shared/state-machine.js';
import type { Project, ProjectStatus } from '../../store/types.js';

/** docs/01-requirements/state-machines.md#dự-án-project */
export const PROJECT_TRANSITIONS: Transitions<ProjectStatus> = {
  surveying: ['quoted', 'cancelled'],
  quoted: ['contracted', 'cancelled'],
  contracted: ['in_progress'],
  in_progress: ['acceptance'],
  acceptance: ['warranty'],
  warranty: ['closed'],
};

/** Đổi trạng thái dự án (chỉ gateway, theo bảng). Trả bản mới. */
export async function moveProject(store: Deps['store'], p: Project, to: ProjectStatus): Promise<Project> {
  assertTransition(PROJECT_TRANSITIONS, p.status, to);
  return store.projects.update(p.id, { status: to });
}

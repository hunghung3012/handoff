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

/** F1 [3]: chỉ chuyển khi trạng thái dự án vẫn khớp lúc kiểm tra. */
export async function moveProject(store: Deps['store'], p: Project, to: ProjectStatus): Promise<Project> {
  assertTransition(PROJECT_TRANSITIONS, p.status, to);
  return store.projects.updateIfStatus(p.id, p.status, { status: to });
}

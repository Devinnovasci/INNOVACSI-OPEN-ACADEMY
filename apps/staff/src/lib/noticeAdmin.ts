export type NoticeKind = 'planned_maintenance' | 'disruption' | 'service_change';

export type NoticeStatus =
  'draft' | 'pending_approval' | 'scheduled' | 'active' | 'resolved' | 'expired' | 'cancelled';

export type NoticePortal = 'www' | 'apply' | 'learn' | 'staff' | 'verify' | 'alumni' | 'signin';

export interface NoticeCapabilities {
  manage: boolean;
  approve: boolean;
  publish: boolean;
  breach_clear: boolean;
  breach_approve: boolean;
}

export interface NoticeComponent {
  code: string;
  name: string;
  description: string | null;
  owner_role: string | null;
  is_external: boolean;
}

export interface NoticeTemplate {
  code: string;
  kind: NoticeKind;
  label: string;
  strip_text: string;
  detail_text: string;
}

export interface NoticeWindow {
  id: string;
  starts_at: string;
  ends_at: string;
  impact: string;
  reason: string;
  status: string;
  components: string[];
}

export interface NoticeSettings {
  labels: Record<string, string>;
  lead_time_hours_planned_maintenance: number;
  disruption_update_minutes: number;
  approvers: string[];
  max_visible: number;
  admin_list_max: number;
  finished_display_minutes: number;
}

export interface NoticeUpdate {
  id: string;
  at: string;
  text: string;
  new_phase: string | null;
  revision: number;
}

export interface NoticeRecord {
  id: string;
  kind: NoticeKind;
  status: NoticeStatus;
  label: string;
  strip_text: string;
  detail_text: string;
  starts_at: string;
  ends_at: string | null;
  next_update_at: string | null;
  window_id: string | null;
  revision: number;
  dismissible: boolean;
  notify: boolean;
  emergency: boolean;
  emergency_reason: string | null;
  breach_wording: boolean;
  breach_cleared_at: string | null;
  breach_approved_at: string | null;
  external_service_note: string | null;
  resolved_text: string | null;
  created_by: string;
  approved_by: string | null;
  approved_at: string | null;
  published_at: string | null;
  created_at: string;
  updated_at: string;
  components: string[];
  portals: string[];
  roles: string[];
  window_status: string | null;
  window_starts_at: string | null;
  window_ends_at: string | null;
  approval_status: string | null;
  updates: NoticeUpdate[];
}

export interface NoticeContext {
  capabilities: NoticeCapabilities;
  components: NoticeComponent[];
  templates: NoticeTemplate[];
  windows: NoticeWindow[];
  settings: NoticeSettings;
}

export interface NoticeDraft {
  kind: NoticeKind;
  label: string;
  strip_text: string;
  detail_text: string;
  starts_at: string;
  ends_at: string;
  next_update_at: string;
  components: string[];
  portals: NoticePortal[];
  notify: boolean;
  dismissible: boolean;
  breach_wording: boolean;
  external_service_note: string;
  window_mode: 'new' | 'existing';
  window_id: string;
  window_reason: string;
  window_impact: string;
  emergency: boolean;
  emergency_reason: string;
  template_code: string;
}

export const NOTICE_PORTALS: { value: NoticePortal; label: string }[] = [
  { value: 'www', label: 'Public site' },
  { value: 'apply', label: 'Apply' },
  { value: 'learn', label: 'Student Portal' },
  { value: 'staff', label: 'Staff Portal' },
  { value: 'verify', label: 'Verify' },
  { value: 'alumni', label: 'Alumni view' },
  { value: 'signin', label: 'Sign-in pages' },
];

export const NOTICE_KINDS: { value: NoticeKind; label: string }[] = [
  { value: 'disruption', label: 'Service disruption' },
  { value: 'planned_maintenance', label: 'Planned maintenance' },
  { value: 'service_change', label: 'Service change' },
];

export function kindLabel(kind: NoticeKind, settings?: NoticeSettings | null): string {
  return settings?.labels?.[kind] || NOTICE_KINDS.find(item => item.value === kind)?.label || kind;
}

export function statusLabel(status: NoticeStatus): string {
  const labels: Record<NoticeStatus, string> = {
    draft: 'Draft',
    pending_approval: 'Awaiting approval',
    scheduled: 'Approved and scheduled',
    active: 'Live',
    resolved: 'Resolved',
    expired: 'Finished',
    cancelled: 'Cancelled',
  };
  return labels[status];
}

export function statusVariant(
  status: NoticeStatus
): 'default' | 'success' | 'warning' | 'error' | 'info' | 'ai' | 'neutral' {
  if (status === 'active') return 'success';
  if (status === 'pending_approval' || status === 'scheduled') return 'warning';
  if (status === 'cancelled' || status === 'expired') return 'neutral';
  if (status === 'resolved') return 'info';
  return 'default';
}

export function canManage(context: NoticeContext | null): boolean {
  return Boolean(context?.capabilities.manage);
}

export function canApprove(
  notice: NoticeRecord,
  userId: string,
  context: NoticeContext | null
): boolean {
  return Boolean(
    context?.capabilities.approve &&
    notice.status === 'pending_approval' &&
    notice.created_by !== userId
  );
}

export function canReject(
  notice: NoticeRecord,
  userId: string,
  context: NoticeContext | null
): boolean {
  return canApprove(notice, userId, context);
}

export function canSubmit(notice: NoticeRecord, context: NoticeContext | null): boolean {
  return Boolean(context?.capabilities.manage && notice.status === 'draft');
}

export function canPublish(notice: NoticeRecord, context: NoticeContext | null): boolean {
  const breachReady =
    !notice.breach_wording || Boolean(notice.breach_cleared_at && notice.breach_approved_at);
  return Boolean(
    context?.capabilities.publish &&
    notice.status === 'draft' &&
    notice.kind === 'disruption' &&
    breachReady
  );
}

export function canUpdate(notice: NoticeRecord, context: NoticeContext | null): boolean {
  return Boolean(context?.capabilities.manage && notice.status === 'active');
}

export function canResolve(notice: NoticeRecord, context: NoticeContext | null): boolean {
  return Boolean(context?.capabilities.manage && notice.status === 'active');
}

export function canCancel(notice: NoticeRecord, context: NoticeContext | null): boolean {
  return Boolean(
    context?.capabilities.manage && !['resolved', 'expired', 'cancelled'].includes(notice.status)
  );
}

export function canClearBreach(notice: NoticeRecord, context: NoticeContext | null): boolean {
  return Boolean(
    context?.capabilities.breach_clear && notice.breach_wording && !notice.breach_cleared_at
  );
}

export function canApproveBreach(notice: NoticeRecord, context: NoticeContext | null): boolean {
  return Boolean(
    context?.capabilities.breach_approve &&
    notice.breach_wording &&
    Boolean(notice.breach_cleared_at) &&
    !notice.breach_approved_at
  );
}

export function toLocalInput(iso: string | null | undefined): string {
  if (!iso) return '';
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return '';
  const offset = date.getTimezoneOffset() * 60_000;
  return new Date(date.getTime() - offset).toISOString().slice(0, 16);
}

export function fromLocalInput(value: string): string | null {
  if (!value) return null;
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? null : date.toISOString();
}

export function defaultDraft(context: NoticeContext | null): NoticeDraft {
  const now = new Date();
  const starts = new Date(now.getTime() + 5 * 60_000);
  const ends = new Date(starts.getTime() + 60 * 60_000);
  const nextUpdate = new Date(
    now.getTime() + (context?.settings.disruption_update_minutes || 30) * 60_000
  );
  return {
    kind: 'disruption',
    label: '',
    strip_text: '',
    detail_text: '',
    starts_at: toLocalInput(starts.toISOString()),
    ends_at: toLocalInput(ends.toISOString()),
    next_update_at: toLocalInput(nextUpdate.toISOString()),
    components: [],
    portals: ['learn'],
    notify: false,
    dismissible: true,
    breach_wording: false,
    external_service_note: '',
    window_mode: 'new',
    window_id: '',
    window_reason: '',
    window_impact: 'degraded',
    emergency: false,
    emergency_reason: '',
    template_code: '',
  };
}

export function renderTemplate(text: string, values: Record<string, string>): string {
  return text
    .replace(/\{\{\s*([a-z_]+)\s*\}\}/gi, (_, key: string) => (values[key] || '').trim())
    .replace(/\s{2,}/g, ' ')
    .trim();
}

export function templateValues(
  draft: NoticeDraft,
  components: NoticeComponent[]
): Record<string, string> {
  const names = draft.components
    .map(code => components.find(component => component.code === code)?.name || code)
    .join(', ');
  return {
    component: names,
    when: draft.starts_at ? new Date(draft.starts_at).toLocaleString() : '',
    impact: draft.window_impact,
    detail: draft.detail_text,
    change: draft.strip_text,
    next_update: draft.next_update_at ? new Date(draft.next_update_at).toLocaleString() : '',
  };
}

export function validateNoticeDraft(draft: NoticeDraft, context: NoticeContext | null): string[] {
  const errors: string[] = [];
  const strip = draft.strip_text.trim();
  const detail = draft.detail_text.trim();
  if (!strip) errors.push('The strip text is required.');
  if (strip.length > 240) errors.push('The strip text must be 240 characters or fewer.');
  if (detail.length > 2000) errors.push('The detail text must be 2,000 characters or fewer.');
  if (/[<>]/.test(strip) || /[<>]/.test(detail)) {
    errors.push('Notice text is plain text and cannot contain angle brackets.');
  }
  if (draft.components.length === 0) errors.push('Choose at least one service component.');
  if (draft.portals.length === 0) errors.push('Choose at least one portal.');
  if (!draft.starts_at) errors.push('Choose a start time.');

  const external = draft.components.some(
    code => context?.components.find(component => component.code === code)?.is_external
  );
  if (external && !draft.external_service_note.trim()) {
    errors.push('An external service notice must name the external provider in plain words.');
  }

  if (draft.kind === 'planned_maintenance') {
    if (!draft.ends_at) errors.push('Planned maintenance needs an end time.');
    if (draft.window_mode === 'new') {
      if (!draft.window_reason.trim()) errors.push('Give the reason for the maintenance window.');
      if (!draft.window_id && !draft.starts_at) errors.push('The window needs a start time.');
    } else if (!draft.window_id) {
      errors.push('Choose an existing draft window.');
    }
  }

  if (draft.kind === 'disruption' && !draft.next_update_at) {
    errors.push('A disruption needs a next-update time.');
  }

  if (draft.emergency && !draft.emergency_reason.trim()) {
    errors.push('An emergency needs a reason.');
  }

  return errors;
}

export function leadTimeWarning(draft: NoticeDraft, context: NoticeContext | null): string | null {
  if (draft.kind !== 'planned_maintenance' || !draft.starts_at || !context) return null;
  const hours = (new Date(draft.starts_at).getTime() - Date.now()) / 3_600_000;
  if (hours >= context.settings.lead_time_hours_planned_maintenance) return null;
  return `This window starts in ${hours.toFixed(1)} hours. Planned maintenance needs ${context.settings.lead_time_hours_planned_maintenance} hours. Mark it an emergency with a reason, or move the window.`;
}

export function formatDateTime(iso: string | null | undefined): string {
  if (!iso) return 'Not set';
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return 'Not set';
  const local = new Intl.DateTimeFormat(undefined, {
    year: 'numeric',
    month: 'short',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    timeZoneName: 'short',
  }).format(date);
  return `${local} (${date.toISOString().replace(/\.\d{3}Z$/, 'Z')} UTC)`;
}

export function formatRpcError(error: unknown): string {
  if (!error) return 'The request failed. Try again.';
  const record = error as { message?: string; details?: string; code?: string };
  const message = (record.message || '').trim();
  const detail = (record.details || '').trim();
  if (message && detail && !message.includes(detail)) return `${message}: ${detail}`;
  if (message) return message;
  if (error instanceof Error) return error.message;
  return 'The request failed. Try again.';
}

export function guardMessages(guard: unknown): string[] {
  if (!guard || typeof guard !== 'object') return [];
  const record = guard as Record<string, unknown>;
  const messages: string[] = [];
  if (record.blocked === true) messages.push('The window overlaps a protected period.');
  if (Array.isArray(record.unavailable_sources) && record.unavailable_sources.length > 0) {
    messages.push(`A guard source did not answer: ${record.unavailable_sources.join(', ')}.`);
  }
  if (Array.isArray(record.conflicts)) {
    for (const conflict of record.conflicts) {
      if (!conflict || typeof conflict !== 'object') continue;
      const item = conflict as Record<string, unknown>;
      const name = typeof item.rule === 'string' ? item.rule : 'Protected period';
      const action = typeof item.action === 'string' ? item.action : 'blocks';
      messages.push(`${name}: ${action}.`);
    }
  }
  return messages;
}

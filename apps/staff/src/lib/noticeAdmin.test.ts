import {
  canApprove,
  canApproveBreach,
  canCancel,
  canClearBreach,
  canPublish,
  canResolve,
  canSubmit,
  defaultDraft,
  formatDateTime,
  formatRpcError,
  fromLocalInput,
  guardMessages,
  leadTimeWarning,
  renderTemplate,
  statusLabel,
  toLocalInput,
  validateNoticeDraft,
  type NoticeContext,
  type NoticeRecord,
} from './noticeAdmin';

const context: NoticeContext = {
  capabilities: {
    manage: true,
    approve: false,
    publish: true,
    breach_clear: false,
    breach_approve: false,
  },
  components: [
    {
      code: 'learn_portal',
      name: 'Student Portal',
      description: null,
      owner_role: 'SystemAdmin',
      is_external: false,
    },
    {
      code: 'conferencing',
      name: 'Conferencing',
      description: null,
      owner_role: 'ProgrammeLead',
      is_external: true,
    },
  ],
  templates: [],
  windows: [],
  settings: {
    labels: { planned_maintenance: 'Planned maintenance' },
    lead_time_hours_planned_maintenance: 72,
    disruption_update_minutes: 30,
    approvers: ['AcademicDirector'],
    max_visible: 1,
    admin_list_max: 100,
    finished_display_minutes: 60,
  },
};

const notice: NoticeRecord = {
  id: 'notice-1',
  kind: 'disruption',
  status: 'draft',
  label: 'Disruption',
  strip_text: 'The Student Portal is not working.',
  detail_text: 'We are working on it.',
  starts_at: '2026-01-01T10:00:00.000Z',
  ends_at: null,
  next_update_at: '2026-01-01T10:30:00.000Z',
  window_id: null,
  revision: 1,
  dismissible: true,
  notify: true,
  emergency: false,
  emergency_reason: null,
  breach_wording: false,
  breach_cleared_at: null,
  breach_approved_at: null,
  external_service_note: null,
  resolved_text: null,
  created_by: 'creator',
  approved_by: null,
  approved_at: null,
  published_at: null,
  created_at: '2026-01-01T09:00:00.000Z',
  updated_at: '2026-01-01T09:00:00.000Z',
  components: ['learn_portal'],
  portals: ['learn'],
  roles: [],
  window_status: null,
  window_starts_at: null,
  window_ends_at: null,
  approval_status: null,
  updates: [],
};

describe('notice administration form', () => {
  it('starts a disruption with a thirty-minute next update', () => {
    const draft = defaultDraft(context);
    expect(draft.kind).toBe('disruption');
    expect(draft.portals).toEqual(['learn']);
    expect(draft.next_update_at).not.toBe('');
  });

  it('rejects an empty draft', () => {
    const errors = validateNoticeDraft(defaultDraft(context), context);
    expect(errors).toContain('The strip text is required.');
    expect(errors).toContain('Choose at least one service component.');
  });

  it('requires an external service note when an external component is selected', () => {
    const draft = {
      ...defaultDraft(context),
      strip_text: 'The conferencing service is unavailable.',
      components: ['conferencing'],
    };
    expect(validateNoticeDraft(draft, context)).toContain(
      'An external service notice must name the external provider in plain words.'
    );
  });

  it('accepts a complete disruption', () => {
    const draft = {
      ...defaultDraft(context),
      strip_text: 'The Student Portal is not working.',
      components: ['learn_portal'],
    };
    expect(validateNoticeDraft(draft, context)).toEqual([]);
  });

  it('requires a window, end time and reason for planned maintenance', () => {
    const draft = {
      ...defaultDraft(context),
      kind: 'planned_maintenance' as const,
      strip_text: 'Planned maintenance.',
      components: ['learn_portal'],
      ends_at: '',
      window_reason: '',
    };
    const errors = validateNoticeDraft(draft, context);
    expect(errors).toContain('Planned maintenance needs an end time.');
    expect(errors).toContain('Give the reason for the maintenance window.');
  });

  it('warns when planned maintenance is inside the lead time', () => {
    const starts = new Date(Date.now() + 2 * 3_600_000);
    const draft = {
      ...defaultDraft(context),
      kind: 'planned_maintenance' as const,
      starts_at: toLocalInput(starts.toISOString()),
    };
    expect(leadTimeWarning(draft, context)).toContain('72 hours');
  });

  it('does not warn when the window is beyond the lead time', () => {
    const starts = new Date(Date.now() + 100 * 3_600_000);
    const draft = {
      ...defaultDraft(context),
      kind: 'planned_maintenance' as const,
      starts_at: toLocalInput(starts.toISOString()),
    };
    expect(leadTimeWarning(draft, context)).toBeNull();
  });

  it('renders approved template placeholders', () => {
    expect(
      renderTemplate('{{component}} is not working. Next update by {{next_update}}.', {
        component: 'Student Portal',
        next_update: '10:30',
      })
    ).toBe('Student Portal is not working. Next update by 10:30.');
  });

  it('round-trips a local datetime input', () => {
    const value = '2026-05-04T09:30';
    expect(toLocalInput(fromLocalInput(value))).toBe(value);
  });
});

describe('notice administration actions', () => {
  it('lets the creator submit but not approve their own notice', () => {
    const pending = { ...notice, status: 'pending_approval' as const };
    expect(canSubmit(notice, context)).toBe(true);
    expect(
      canApprove(pending, 'creator', {
        ...context,
        capabilities: { ...context.capabilities, approve: true },
      })
    ).toBe(false);
    expect(
      canApprove(pending, 'other', {
        ...context,
        capabilities: { ...context.capabilities, approve: true },
      })
    ).toBe(true);
  });

  it('publishes only a cleared draft disruption', () => {
    expect(canPublish(notice, context)).toBe(true);
    expect(canPublish({ ...notice, status: 'scheduled' }, context)).toBe(false);
    expect(canPublish({ ...notice, kind: 'service_change' }, context)).toBe(false);
    expect(canPublish({ ...notice, kind: 'planned_maintenance' }, context)).toBe(false);
    expect(canPublish({ ...notice, breach_wording: true }, context)).toBe(false);
    expect(
      canPublish(
        {
          ...notice,
          breach_wording: true,
          breach_cleared_at: '2026-12-07T08:00:00Z',
          breach_approved_at: '2026-12-07T08:05:00Z',
        },
        context
      )
    ).toBe(true);
  });

  it('resolves only live notices and cancels open ones', () => {
    expect(canResolve({ ...notice, status: 'active' }, context)).toBe(true);
    expect(canResolve({ ...notice, status: 'scheduled' }, context)).toBe(false);
    expect(canCancel({ ...notice, status: 'active' }, context)).toBe(true);
    expect(canCancel({ ...notice, status: 'cancelled' }, context)).toBe(false);
  });

  it('gates breach wording on both clearances', () => {
    const breach = { ...notice, breach_wording: true };
    const dpo = { ...context, capabilities: { ...context.capabilities, breach_clear: true } };
    const director = {
      ...context,
      capabilities: { ...context.capabilities, breach_approve: true },
    };
    expect(canClearBreach(breach, dpo)).toBe(true);
    expect(canApproveBreach(breach, director)).toBe(false);
    expect(
      canApproveBreach({ ...breach, breach_cleared_at: '2026-01-01T10:00:00Z' }, director)
    ).toBe(true);
  });

  it('labels statuses and formats times', () => {
    expect(statusLabel('pending_approval')).toBe('Awaiting approval');
    expect(formatDateTime('2026-01-01T10:00:00.000Z')).toContain('2026');
    expect(formatDateTime(null)).toBe('Not set');
  });

  it('turns guard findings and RPC errors into readable text', () => {
    expect(
      guardMessages({ blocked: true, conflicts: [{ rule: 'results_week', action: 'block' }] })
    ).toEqual(['The window overlaps a protected period.', 'results_week: block.']);
    expect(formatRpcError({ message: 'lead_time_violation', details: 'needs 72 hours' })).toBe(
      'lead_time_violation: needs 72 hours'
    );
  });
});

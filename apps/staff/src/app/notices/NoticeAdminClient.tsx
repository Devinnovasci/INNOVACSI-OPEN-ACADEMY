'use client';

import React from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import {
  Alert,
  Badge,
  Button,
  Card,
  Checkbox,
  Container,
  Input,
  RadioGroup,
  Section,
  Select,
  Spinner,
  Stack,
  Textarea,
  colours,
  borderRadius,
  spacing,
  typography,
} from '@innovasci/ui';
import { getClient } from '@innovasci/auth/client';
import {
  NOTICE_KINDS,
  NOTICE_PORTALS,
  canApprove,
  canApproveBreach,
  canCancel,
  canClearBreach,
  canManage,
  canPublish,
  canReject,
  canResolve,
  canSubmit,
  canUpdate,
  defaultDraft,
  formatDateTime,
  formatRpcError,
  fromLocalInput,
  guardMessages,
  kindLabel,
  leadTimeWarning,
  renderTemplate,
  statusLabel,
  statusVariant,
  templateValues,
  validateNoticeDraft,
  type NoticeContext,
  type NoticeDraft,
  type NoticeRecord,
  type NoticeStatus,
  type NoticePortal,
  toLocalInput,
} from '../../lib/noticeAdmin';

interface Job {
  job_code: string;
  name: string;
  scheduled_at: string;
  status: string;
  owner_role: string;
}

interface AudiencePreview {
  total_people: number;
  students: number;
  staff: number;
  by_role: Record<string, number>;
  by_portal: string[];
}

type ActionKind =
  | 'submit'
  | 'approve'
  | 'reject'
  | 'publish'
  | 'update'
  | 'resolve'
  | 'cancel'
  | 'breach-clear'
  | 'breach-approve';

interface ActionState {
  id: string;
  kind: ActionKind;
}

const IMPACT_OPTIONS = [
  { value: 'full_outage', label: 'Full outage' },
  { value: 'degraded', label: 'Degraded service' },
  { value: 'read_only', label: 'Read-only' },
];

const STATUS_ORDER: Record<NoticeStatus, number> = {
  active: 0,
  pending_approval: 1,
  scheduled: 2,
  draft: 3,
  resolved: 4,
  expired: 5,
  cancelled: 6,
};

function SectionTitle({ children }: { children: React.ReactNode }) {
  return (
    <h2
      style={{
        margin: 0,
        fontFamily: typography.fontFamily.display.join(', '),
        fontSize: typography.fontSize['2xl'],
        color: colours.darkNavy,
      }}
    >
      {children}
    </h2>
  );
}

function Meta({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div>
      <dt
        style={{
          margin: 0,
          color: colours.darkNavy,
          fontSize: typography.fontSize.xs,
          fontWeight: typography.fontWeight.semibold,
          letterSpacing: typography.letterSpacing.wide,
          textTransform: 'uppercase',
          opacity: 0.7,
        }}
      >
        {label}
      </dt>
      <dd style={{ margin: `${spacing[1]} 0 0`, color: colours.darkNavy }}>{children}</dd>
    </div>
  );
}

function ToggleGroup<T extends string>({
  values,
  selected,
  onToggle,
  labelFor,
}: {
  values: T[];
  selected: T[];
  onToggle: (value: T) => void;
  labelFor: (value: T) => string;
}) {
  return (
    <div
      style={{
        display: 'grid',
        gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))',
        gap: spacing[3],
      }}
    >
      {values.map(value => (
        <Checkbox
          key={value}
          label={labelFor(value)}
          checked={selected.includes(value)}
          onChange={() => onToggle(value)}
        />
      ))}
    </div>
  );
}

function NoticeCard({
  notice,
  context,
  userId,
  action,
  setAction,
  onAction,
  audience,
  onPreview,
  busy,
}: {
  notice: NoticeRecord;
  context: NoticeContext;
  userId: string;
  action: ActionState | null;
  setAction: (action: ActionState | null) => void;
  onAction: (kind: ActionKind, notice: NoticeRecord, reason: string, text: string) => Promise<void>;
  audience: AudiencePreview | undefined;
  onPreview: (id: string) => Promise<void>;
  busy: boolean;
}) {
  const [reason, setReason] = React.useState('');
  const [text, setText] = React.useState('');
  const openAction = action?.id === notice.id ? action.kind : null;

  const start = (kind: ActionKind) => {
    setReason('');
    setText('');
    setAction({ id: notice.id, kind });
  };

  const submit = async () => {
    if (!openAction) return;
    await onAction(openAction, notice, reason, text);
  };

  const needsReason = openAction === 'reject' || openAction === 'cancel';
  const needsText = openAction === 'update' || openAction === 'resolve';
  const canAct =
    canSubmit(notice, context) ||
    canApprove(notice, userId, context) ||
    canReject(notice, userId, context) ||
    canPublish(notice, context) ||
    canUpdate(notice, context) ||
    canResolve(notice, context) ||
    canCancel(notice, context) ||
    canClearBreach(notice, context) ||
    canApproveBreach(notice, context);

  return (
    <Card variant="outlined" padding="lg">
      <Stack gap={4}>
        <div
          style={{
            display: 'flex',
            justifyContent: 'space-between',
            gap: spacing[3],
            flexWrap: 'wrap',
            alignItems: 'flex-start',
          }}
        >
          <div style={{ minWidth: 0 }}>
            <div
              style={{ display: 'flex', gap: spacing[2], flexWrap: 'wrap', alignItems: 'center' }}
            >
              <Badge variant={statusVariant(notice.status)}>{statusLabel(notice.status)}</Badge>
              <Badge variant="neutral">{kindLabel(notice.kind, context.settings)}</Badge>
              {notice.emergency ? <Badge variant="warning">Emergency</Badge> : null}
              {notice.breach_wording ? <Badge variant="warning">Breach wording</Badge> : null}
            </div>
            <h3
              style={{
                margin: `${spacing[2]} 0 0`,
                color: colours.darkNavy,
                fontSize: typography.fontSize.lg,
              }}
            >
              {notice.label}
            </h3>
            <p style={{ margin: `${spacing[1]} 0 0`, color: colours.darkNavy }}>
              {notice.strip_text}
            </p>
          </div>
          <p
            style={{
              margin: 0,
              color: colours.darkNavy,
              fontSize: typography.fontSize.sm,
              opacity: 0.8,
              textAlign: 'right',
            }}
          >
            Revision {notice.revision}
            <br />
            {notice.published_at
              ? `Published ${formatDateTime(notice.published_at)}`
              : `Created ${formatDateTime(notice.created_at)}`}
          </p>
        </div>

        <dl
          style={{
            display: 'grid',
            gridTemplateColumns: 'repeat(auto-fit, minmax(210px, 1fr))',
            gap: spacing[3],
            margin: 0,
          }}
        >
          <Meta label="Starts">{formatDateTime(notice.starts_at)}</Meta>
          <Meta label="Ends">{formatDateTime(notice.ends_at)}</Meta>
          <Meta label="Next update">{formatDateTime(notice.next_update_at)}</Meta>
          <Meta label="Portals">{notice.portals.join(', ') || 'All portals'}</Meta>
          <Meta label="Components">{notice.components.join(', ') || 'None recorded'}</Meta>
          <Meta label="Approval">{notice.approval_status || 'Not submitted'}</Meta>
          {notice.window_id ? (
            <Meta label="Window">
              {notice.window_status || 'Recorded'} · {formatDateTime(notice.window_starts_at)} to{' '}
              {formatDateTime(notice.window_ends_at)}
            </Meta>
          ) : null}
          {notice.external_service_note ? (
            <Meta label="External service">{notice.external_service_note}</Meta>
          ) : null}
          {notice.breach_wording ? (
            <Meta label="Breach clearance">
              {notice.breach_cleared_at ? 'DPO cleared' : 'DPO clearance pending'} ·{' '}
              {notice.breach_approved_at
                ? 'Academic Director approved'
                : 'Director approval pending'}
            </Meta>
          ) : null}
        </dl>

        {notice.detail_text ? (
          <div
            style={{
              backgroundColor: 'rgba(16, 42, 114, 0.04)',
              borderRadius: borderRadius.lg,
              padding: spacing[4],
              color: colours.darkNavy,
            }}
          >
            {notice.detail_text}
          </div>
        ) : null}

        {notice.updates.length > 0 ? (
          <div>
            <p
              style={{
                margin: 0,
                color: colours.darkNavy,
                fontSize: typography.fontSize.sm,
                fontWeight: typography.fontWeight.semibold,
              }}
            >
              Updates
            </p>
            <Stack gap={2}>
              {notice.updates.map(update => (
                <div
                  key={update.id}
                  style={{
                    borderLeft: `3px solid ${colours.deepBlue}`,
                    paddingLeft: spacing[3],
                    color: colours.darkNavy,
                  }}
                >
                  <span style={{ fontSize: typography.fontSize.xs, opacity: 0.75 }}>
                    {formatDateTime(update.at)} · revision {update.revision}
                  </span>
                  <p style={{ margin: `${spacing[1]} 0 0` }}>{update.text}</p>
                </div>
              ))}
            </Stack>
          </div>
        ) : null}

        {notice.resolved_text ? (
          <Alert variant="success" title="Resolved">
            {notice.resolved_text}
          </Alert>
        ) : null}

        {audience ? (
          <p style={{ margin: 0, color: colours.darkNavy }}>
            This notice reaches <strong>{audience.total_people}</strong> people: {audience.students}{' '}
            students and applicants, {audience.staff} staff.
          </p>
        ) : null}

        <div style={{ display: 'flex', gap: spacing[2], flexWrap: 'wrap' }}>
          <Button variant="outline" size="sm" onClick={() => void onPreview(notice.id)}>
            Preview audience
          </Button>
          {canSubmit(notice, context) ? (
            <Button size="sm" onClick={() => start('submit')} disabled={busy}>
              Submit for approval
            </Button>
          ) : null}
          {canApprove(notice, userId, context) ? (
            <>
              <Button size="sm" onClick={() => start('approve')} disabled={busy}>
                Approve
              </Button>
              <Button variant="outline" size="sm" onClick={() => start('reject')} disabled={busy}>
                Reject
              </Button>
            </>
          ) : null}
          {canPublish(notice, context) ? (
            <Button size="sm" onClick={() => start('publish')} disabled={busy}>
              Publish now
            </Button>
          ) : null}
          {canUpdate(notice, context) ? (
            <Button variant="outline" size="sm" onClick={() => start('update')} disabled={busy}>
              Post update
            </Button>
          ) : null}
          {canResolve(notice, context) ? (
            <Button variant="outline" size="sm" onClick={() => start('resolve')} disabled={busy}>
              Resolve
            </Button>
          ) : null}
          {canCancel(notice, context) ? (
            <Button variant="ghost" size="sm" onClick={() => start('cancel')} disabled={busy}>
              Cancel notice
            </Button>
          ) : null}
          {canClearBreach(notice, context) ? (
            <Button
              variant="outline"
              size="sm"
              onClick={() => start('breach-clear')}
              disabled={busy}
            >
              DPO: clear breach wording
            </Button>
          ) : null}
          {canApproveBreach(notice, context) ? (
            <Button
              variant="outline"
              size="sm"
              onClick={() => start('breach-approve')}
              disabled={busy}
            >
              Director: approve breach wording
            </Button>
          ) : null}
        </div>

        {openAction ? (
          <div
            style={{
              border: `1px solid rgba(16, 42, 114, 0.2)`,
              borderRadius: borderRadius.lg,
              padding: spacing[4],
              backgroundColor: 'rgba(16, 42, 114, 0.03)',
            }}
          >
            <Stack gap={3}>
              {openAction === 'approve' ? (
                <Alert variant="info" title="Second-person approval">
                  Approving publishes this notice under your name. Add a reason if you are
                  overriding a protected-period conflict.
                </Alert>
              ) : null}
              {needsReason ? (
                <Textarea
                  label="Reason"
                  value={reason}
                  onChange={event => setReason(event.target.value)}
                  rows={2}
                  required
                />
              ) : null}
              {needsText ? (
                <Textarea
                  label={openAction === 'resolve' ? 'Resolution text' : 'Update text'}
                  value={text}
                  onChange={event => setText(event.target.value)}
                  rows={3}
                  required
                />
              ) : null}
              <div style={{ display: 'flex', gap: spacing[2], flexWrap: 'wrap' }}>
                <Button
                  size="sm"
                  loading={busy}
                  disabled={busy || (needsReason && !reason.trim()) || (needsText && !text.trim())}
                  onClick={() => void submit()}
                >
                  Confirm {openAction.replace('-', ' ')}
                </Button>
                <Button variant="ghost" size="sm" onClick={() => setAction(null)} disabled={busy}>
                  Close
                </Button>
              </div>
            </Stack>
          </div>
        ) : null}

        {!canAct ? (
          <p style={{ margin: 0, color: colours.darkNavy, fontSize: typography.fontSize.sm }}>
            Your role can read this list but cannot change this notice at this stage.
          </p>
        ) : null}
      </Stack>
    </Card>
  );
}

export default function NoticeAdminClient({ userId }: { userId: string }) {
  const router = useRouter();
  const [context, setContext] = React.useState<NoticeContext | null>(null);
  const [notices, setNotices] = React.useState<NoticeRecord[]>([]);
  const [profileName, setProfileName] = React.useState('');
  const [roles, setRoles] = React.useState<string[]>([]);
  const [loading, setLoading] = React.useState(true);
  const [busy, setBusy] = React.useState(false);
  const [error, setError] = React.useState<string | null>(null);
  const [message, setMessage] = React.useState<string | null>(null);
  const [showCreate, setShowCreate] = React.useState(false);
  const [draft, setDraft] = React.useState<NoticeDraft>(() => defaultDraft(null));
  const [formErrors, setFormErrors] = React.useState<string[]>([]);
  const [guard, setGuard] = React.useState<string[]>([]);
  const [jobs, setJobs] = React.useState<Job[]>([]);
  const [action, setAction] = React.useState<ActionState | null>(null);
  const [audiences, setAudiences] = React.useState<Record<string, AudiencePreview>>({});

  const load = React.useCallback(async () => {
    const supabase = getClient();
    const [contextResult, listResult, profileResult, rolesResult] = await Promise.all([
      supabase.rpc('notice_admin_context'),
      supabase.rpc('notice_admin_list', { p_limit: 100 }),
      supabase.from('my_profile').select('display_name, legal_name').eq('user_id', userId).single(),
      supabase
        .from('my_role_assignments')
        .select('role_type, scope_start_date, scope_end_date')
        .eq('status', 'active'),
    ]);
    if (contextResult.error) throw contextResult.error;
    if (listResult.error) throw listResult.error;
    if (profileResult.error) throw profileResult.error;
    if (rolesResult.error) throw rolesResult.error;

    const nextContext = contextResult.data as NoticeContext;
    const nextNotices = ((listResult.data as NoticeRecord[]) || []).slice().sort((a, b) => {
      const byStatus = STATUS_ORDER[a.status] - STATUS_ORDER[b.status];
      if (byStatus !== 0) return byStatus;
      return new Date(b.starts_at).getTime() - new Date(a.starts_at).getTime();
    });
    const today = new Date().toISOString().slice(0, 10);
    const activeRoles = (rolesResult.data || [])
      .filter(
        (role: { scope_start_date: string; scope_end_date: string | null }) =>
          role.scope_start_date <= today && (!role.scope_end_date || role.scope_end_date >= today)
      )
      .map((role: { role_type: string }) => role.role_type);

    setContext(nextContext);
    setNotices(nextNotices);
    setProfileName(profileResult.data.display_name || profileResult.data.legal_name || 'Staff');
    setRoles(activeRoles);
    setDraft(current =>
      current.components.length === 0 && current.portals.length === 0
        ? defaultDraft(nextContext)
        : current
    );
  }, [userId]);

  React.useEffect(() => {
    let cancelled = false;
    setLoading(true);
    load()
      .catch(caught => {
        if (!cancelled) setError(formatRpcError(caught));
      })
      .finally(() => {
        if (!cancelled) setLoading(false);
      });
    return () => {
      cancelled = true;
    };
  }, [load]);

  React.useEffect(() => {
    if (!draft.window_id) {
      setJobs([]);
      setGuard([]);
      return;
    }
    let cancelled = false;
    const supabase = getClient();
    Promise.all([
      supabase.rpc('notice_jobs', { p_window_id: draft.window_id }),
      supabase.rpc('notice_check_window', { p_window_id: draft.window_id }),
    ])
      .then(([jobResult, guardResult]) => {
        if (cancelled) return;
        if (jobResult.error) throw jobResult.error;
        if (guardResult.error) throw guardResult.error;
        setJobs((jobResult.data as Job[]) || []);
        setGuard(guardMessages(guardResult.data));
      })
      .catch(caught => {
        if (!cancelled) setGuard([formatRpcError(caught)]);
      });
    return () => {
      cancelled = true;
    };
  }, [draft.window_id]);

  const run = async (successMessage: string, operation: () => Promise<void>) => {
    setBusy(true);
    setError(null);
    setMessage(null);
    try {
      await operation();
      await load();
      setMessage(successMessage);
    } catch (caught) {
      try {
        await load();
      } catch {
        // Keep the original error; the reload is only a refresh.
      }
      setError(formatRpcError(caught));
    } finally {
      setBusy(false);
    }
  };

  const createDraft = async () => {
    const errors = validateNoticeDraft(draft, context);
    setFormErrors(errors);
    if (errors.length > 0) return;
    await run('Draft saved. Review it, then submit it for approval.', async () => {
      const supabase = getClient();
      let windowId = draft.window_id || null;

      if (draft.kind === 'planned_maintenance' && draft.window_mode === 'new') {
        const { data, error: windowError } = await supabase.rpc('notice_create_window', {
          p_starts_at: fromLocalInput(draft.starts_at),
          p_ends_at: fromLocalInput(draft.ends_at),
          p_impact: draft.window_impact,
          p_reason: draft.window_reason,
          p_release_id: null,
          p_components: draft.components,
        });
        if (windowError) throw windowError;
        windowId = data as string;
        const { data: guardResult, error: guardError } = await supabase.rpc('notice_check_window', {
          p_window_id: windowId,
        });
        if (guardError) throw guardError;
        const findings = guardMessages(guardResult);
        if (findings.length > 0) {
          setGuard(findings);
          throw new Error(
            'The maintenance window was saved but has guard findings. Choose another window or ask the approver to record an override.'
          );
        }
      }

      const { data: noticeId, error: noticeError } = await supabase.rpc('notice_create_notice', {
        p_kind: draft.kind,
        p_label: draft.label.trim() || null,
        p_strip_text: draft.strip_text,
        p_detail_text: draft.detail_text,
        p_starts_at: fromLocalInput(draft.starts_at),
        p_ends_at: fromLocalInput(draft.ends_at),
        p_window_id: draft.kind === 'planned_maintenance' ? windowId : null,
        p_template_code: draft.template_code || null,
        p_components: draft.components,
        p_portals: draft.portals,
        p_roles: null,
        p_scope_type: null,
        p_scope_id: null,
        p_dismissible: draft.dismissible,
        p_notify: draft.notify,
        p_next_update_at: fromLocalInput(draft.next_update_at),
        p_breach_wording: draft.breach_wording,
        p_slot_ids: [],
        p_external_service_note: draft.external_service_note.trim() || null,
      });
      if (noticeError) throw noticeError;

      if (draft.emergency) {
        const { error: emergencyError } = await supabase.rpc('notice_mark_emergency', {
          p_notice_id: noticeId,
          p_reason: draft.emergency_reason,
        });
        if (emergencyError) throw emergencyError;
      }

      const { data: preview, error: previewError } = await supabase.rpc(
        'notice_admin_audience_preview',
        { p_notice_id: noticeId }
      );
      if (previewError) throw previewError;
      setAudiences(current => ({ ...current, [noticeId as string]: preview as AudiencePreview }));
      setDraft(defaultDraft(context));
      setShowCreate(false);
    });
  };

  const previewAudience = async (noticeId: string) => {
    setError(null);
    try {
      const supabase = getClient();
      const { data, error: previewError } = await supabase.rpc('notice_admin_audience_preview', {
        p_notice_id: noticeId,
      });
      if (previewError) throw previewError;
      setAudiences(current => ({ ...current, [noticeId]: data as AudiencePreview }));
    } catch (caught) {
      setError(formatRpcError(caught));
    }
  };

  const performAction = async (
    kind: ActionKind,
    notice: NoticeRecord,
    reason: string,
    text: string
  ) => {
    const supabase = getClient();
    const success: Record<ActionKind, string> = {
      submit: 'Submitted for second-person approval.',
      approve: 'Approved. The notice is now scheduled.',
      reject: 'Rejected and returned to the System Admin.',
      publish: 'Published. The live feed now carries this notice.',
      update: 'Update posted and the revision increased.',
      resolve: 'Notice resolved.',
      cancel: 'Notice cancelled.',
      'breach-clear': 'Breach wording cleared by the DPO.',
      'breach-approve': 'Breach wording approved by the Academic Director.',
    };
    await run(success[kind], async () => {
      let actionError: unknown = null;
      switch (kind) {
        case 'submit':
          actionError = (await supabase.rpc('notice_submit', { p_notice_id: notice.id })).error;
          break;
        case 'approve':
          actionError = (
            await supabase.rpc('notice_approve', {
              p_notice_id: notice.id,
              p_reason: reason.trim() || null,
            })
          ).error;
          break;
        case 'reject':
          actionError = (
            await supabase.rpc('notice_reject', {
              p_notice_id: notice.id,
              p_reason: reason,
            })
          ).error;
          break;
        case 'publish':
          actionError = (await supabase.rpc('notice_publish', { p_notice_id: notice.id })).error;
          break;
        case 'update':
          actionError = (
            await supabase.rpc('notice_add_update', {
              p_notice_id: notice.id,
              p_text: text,
              p_new_phase: null,
            })
          ).error;
          break;
        case 'resolve':
          actionError = (
            await supabase.rpc('notice_resolve', {
              p_notice_id: notice.id,
              p_text: text,
            })
          ).error;
          break;
        case 'cancel':
          actionError = (
            await supabase.rpc('notice_cancel', {
              p_notice_id: notice.id,
              p_reason: reason,
            })
          ).error;
          break;
        case 'breach-clear':
          actionError = (
            await supabase.rpc('notice_clear_breach_wording', {
              p_notice_id: notice.id,
            })
          ).error;
          break;
        case 'breach-approve':
          actionError = (
            await supabase.rpc('notice_approve_breach_wording', {
              p_notice_id: notice.id,
            })
          ).error;
          break;
      }
      if (actionError) throw actionError;
      setAction(null);
    });
  };

  const signOut = async () => {
    const supabase = getClient();
    await supabase.auth.signOut();
    router.replace('/signin');
    router.refresh();
  };

  if (loading && !context) {
    return (
      <Section variant="default" size="sm">
        <Container size="lg">
          <div style={{ display: 'flex', justifyContent: 'center', padding: spacing[16] }}>
            <div style={{ textAlign: 'center', color: colours.darkNavy }}>
              <Spinner size="lg" />
              <p style={{ marginTop: spacing[3] }}>Loading the notice desk</p>
            </div>
          </div>
        </Container>
      </Section>
    );
  }

  if (!context) {
    return (
      <Section variant="default" size="sm">
        <Container size="md">
          <Alert variant="error" title="The notice desk could not open">
            {error || 'The notice administration context was not returned.'}
          </Alert>
          <div style={{ marginTop: spacing[4], display: 'flex', gap: spacing[2] }}>
            <Button onClick={() => void load()}>Try again</Button>
            <Button variant="ghost" onClick={() => void signOut()}>
              Sign out
            </Button>
          </div>
        </Container>
      </Section>
    );
  }

  const warning = leadTimeWarning(draft, context);
  const templateOptions = context.templates
    .filter(template => template.kind === draft.kind)
    .map(template => ({ value: template.code, label: template.label }));
  const canCreate = canManage(context);

  return (
    <>
      <header style={{ backgroundColor: colours.darkNavy, color: colours.white }}>
        <Container size="xl">
          <div
            style={{
              display: 'flex',
              justifyContent: 'space-between',
              gap: spacing[4],
              alignItems: 'center',
              paddingTop: spacing[6],
              paddingBottom: spacing[6],
              flexWrap: 'wrap',
            }}
          >
            <div>
              <p
                style={{
                  margin: 0,
                  color: colours.white,
                  opacity: 0.75,
                  fontSize: typography.fontSize.sm,
                  letterSpacing: typography.letterSpacing.wide,
                  textTransform: 'uppercase',
                }}
              >
                Staff portal · Service notices
              </p>
              <h1
                style={{
                  margin: `${spacing[1]} 0 ${spacing[1]}`,
                  color: colours.white,
                  fontFamily: typography.fontFamily.display.join(', '),
                  fontSize: typography.fontSize['3xl'],
                }}
              >
                Notice desk
              </h1>
              <p style={{ margin: 0, color: colours.white, opacity: 0.85 }}>
                {profileName} · {roles.join(', ') || 'No active role'}
              </p>
            </div>
            <div
              style={{
                display: 'flex',
                gap: spacing[3],
                alignItems: 'center',
                flexWrap: 'wrap',
              }}
            >
              {roles.includes('SuperAdmin') ? (
                <Link href="/team" style={{ color: colours.white, textDecoration: 'underline' }}>
                  Team
                </Link>
              ) : null}
              <Button
                variant="outline"
                onClick={() => void signOut()}
                style={{ color: colours.white, borderColor: colours.white }}
              >
                Sign out
              </Button>
            </div>
          </div>
        </Container>
      </header>

      <Section variant="alt" size="sm">
        <Container size="xl">
          <Stack gap={6}>
            {message ? (
              <Alert variant="success" title="Done" dismissible onDismiss={() => setMessage(null)}>
                {message}
              </Alert>
            ) : null}
            {error ? (
              <Alert
                variant="error"
                title="The action did not complete"
                dismissible
                onDismiss={() => setError(null)}
              >
                {error}
              </Alert>
            ) : null}

            <div
              style={{
                display: 'grid',
                gridTemplateColumns: 'repeat(auto-fit, minmax(240px, 1fr))',
                gap: spacing[4],
              }}
            >
              <Card variant="default" padding="md">
                <p style={{ margin: 0, color: colours.darkNavy, fontSize: typography.fontSize.sm }}>
                  Open notices
                </p>
                <p
                  style={{
                    margin: `${spacing[1]} 0 0`,
                    color: colours.darkNavy,
                    fontSize: typography.fontSize['3xl'],
                    fontWeight: typography.fontWeight.bold,
                  }}
                >
                  {
                    notices.filter(notice =>
                      ['draft', 'pending_approval', 'scheduled', 'active'].includes(notice.status)
                    ).length
                  }
                </p>
              </Card>
              <Card variant="default" padding="md">
                <p style={{ margin: 0, color: colours.darkNavy, fontSize: typography.fontSize.sm }}>
                  Awaiting a second person
                </p>
                <p
                  style={{
                    margin: `${spacing[1]} 0 0`,
                    color: colours.darkNavy,
                    fontSize: typography.fontSize['3xl'],
                    fontWeight: typography.fontWeight.bold,
                  }}
                >
                  {notices.filter(notice => notice.status === 'pending_approval').length}
                </p>
              </Card>
              <Card variant="default" padding="md">
                <p style={{ margin: 0, color: colours.darkNavy, fontSize: typography.fontSize.sm }}>
                  Your access
                </p>
                <p style={{ margin: `${spacing[1]} 0 0`, color: colours.darkNavy }}>
                  {context.capabilities.manage
                    ? 'System Admin: create, submit, publish and close.'
                    : context.capabilities.approve
                      ? 'Approver: review and decide. Creation needs a System Admin.'
                      : 'Read-only notice access.'}
                </p>
              </Card>
            </div>

            {canCreate ? (
              <div>
                <Button
                  size="lg"
                  onClick={() => {
                    setShowCreate(current => !current);
                    setFormErrors([]);
                    setGuard([]);
                  }}
                >
                  {showCreate ? 'Close the draft form' : 'Create a notice'}
                </Button>
              </div>
            ) : null}

            {showCreate && canCreate ? (
              <Card variant="elevated" padding="lg">
                <Stack gap={5}>
                  <div>
                    <SectionTitle>New notice</SectionTitle>
                    <p style={{ margin: `${spacing[1]} 0 0`, color: colours.darkNavy }}>
                      The wording, components and window are stored as data. Submitting needs a
                      second person; publishing is recorded in the audit log.
                    </p>
                  </div>

                  {formErrors.length > 0 ? (
                    <Alert variant="error" title="Check the form">
                      <ul style={{ margin: 0, paddingLeft: spacing[5] }}>
                        {formErrors.map(item => (
                          <li key={item}>{item}</li>
                        ))}
                      </ul>
                    </Alert>
                  ) : null}

                  <div
                    style={{
                      display: 'grid',
                      gridTemplateColumns: 'repeat(auto-fit, minmax(260px, 1fr))',
                      gap: spacing[4],
                    }}
                  >
                    <Select
                      label="Notice kind"
                      options={NOTICE_KINDS}
                      value={draft.kind}
                      onChange={event =>
                        setDraft(current => ({
                          ...current,
                          kind: event.target.value as NoticeDraft['kind'],
                          template_code: '',
                          window_mode: 'new',
                          window_id: '',
                        }))
                      }
                    />
                    <Select
                      label="Approved wording template"
                      options={templateOptions}
                      placeholder="Start from a blank notice"
                      value={draft.template_code}
                      onChange={event => {
                        const code = event.target.value;
                        const template = context.templates.find(item => item.code === code);
                        if (!template) {
                          setDraft(current => ({ ...current, template_code: '' }));
                          return;
                        }
                        setDraft(current => {
                          const next = { ...current, template_code: code, label: template.label };
                          const values = templateValues(next, context.components);
                          return {
                            ...next,
                            strip_text: renderTemplate(template.strip_text, values),
                            detail_text: renderTemplate(template.detail_text, values),
                          };
                        });
                      }}
                    />
                    <Input
                      label="Label"
                      value={draft.label}
                      onChange={event =>
                        setDraft(current => ({ ...current, label: event.target.value }))
                      }
                      hint="Leave blank to use the kind label from settings."
                    />
                  </div>

                  <Textarea
                    label="Strip text"
                    value={draft.strip_text}
                    onChange={event =>
                      setDraft(current => ({ ...current, strip_text: event.target.value }))
                    }
                    rows={2}
                    maxLength={240}
                    hint={`${draft.strip_text.length}/240 characters. Plain text only.`}
                    required
                  />
                  <Textarea
                    label="Detail text"
                    value={draft.detail_text}
                    onChange={event =>
                      setDraft(current => ({ ...current, detail_text: event.target.value }))
                    }
                    rows={4}
                    maxLength={2000}
                    hint={`${draft.detail_text.length}/2,000 characters. Plain text only.`}
                  />

                  <div
                    style={{
                      display: 'grid',
                      gridTemplateColumns: 'repeat(auto-fit, minmax(240px, 1fr))',
                      gap: spacing[4],
                    }}
                  >
                    <Input
                      label="Starts"
                      type="datetime-local"
                      value={draft.starts_at}
                      onChange={event =>
                        setDraft(current => ({ ...current, starts_at: event.target.value }))
                      }
                      required
                    />
                    <Input
                      label={draft.kind === 'planned_maintenance' ? 'Ends' : 'Ends (optional)'}
                      type="datetime-local"
                      value={draft.ends_at}
                      onChange={event =>
                        setDraft(current => ({ ...current, ends_at: event.target.value }))
                      }
                      required={draft.kind === 'planned_maintenance'}
                    />
                    <Input
                      label="Next update"
                      type="datetime-local"
                      value={draft.next_update_at}
                      onChange={event =>
                        setDraft(current => ({ ...current, next_update_at: event.target.value }))
                      }
                      hint={
                        draft.kind === 'disruption'
                          ? `Required for a disruption. Defaults to ${context.settings.disruption_update_minutes} minutes from now.`
                          : 'Optional for this notice kind.'
                      }
                      required={draft.kind === 'disruption'}
                    />
                  </div>

                  {draft.kind === 'planned_maintenance' ? (
                    <div
                      style={{
                        border: `1px solid rgba(16, 42, 114, 0.16)`,
                        borderRadius: borderRadius.lg,
                        padding: spacing[4],
                      }}
                    >
                      <Stack gap={4}>
                        <SectionTitle>Maintenance window</SectionTitle>
                        <RadioGroup
                          label="Window source"
                          orientation="horizontal"
                          options={[
                            { value: 'new', label: 'Create a new window' },
                            { value: 'existing', label: 'Use a saved draft window' },
                          ]}
                          value={draft.window_mode}
                          onChange={value =>
                            setDraft(current => ({
                              ...current,
                              window_mode: value as NoticeDraft['window_mode'],
                              window_id: '',
                            }))
                          }
                        />
                        {draft.window_mode === 'existing' ? (
                          <Select
                            label="Saved draft window"
                            options={context.windows.map(window => ({
                              value: window.id,
                              label: `${formatDateTime(window.starts_at)} · ${window.impact} · ${
                                window.status
                              }`,
                            }))}
                            placeholder={
                              context.windows.length === 0
                                ? 'No draft window is available'
                                : 'Choose a window'
                            }
                            value={draft.window_id}
                            onChange={event => {
                              const window = context.windows.find(
                                item => item.id === event.target.value
                              );
                              if (!window) return;
                              setDraft(current => ({
                                ...current,
                                window_id: window.id,
                                starts_at: toLocalInput(window.starts_at),
                                ends_at: toLocalInput(window.ends_at),
                                window_reason: window.reason,
                                window_impact: window.impact,
                                components: window.components,
                              }));
                            }}
                          />
                        ) : (
                          <>
                            <RadioGroup
                              label="Impact"
                              orientation="horizontal"
                              options={IMPACT_OPTIONS}
                              value={draft.window_impact}
                              onChange={value =>
                                setDraft(current => ({ ...current, window_impact: value }))
                              }
                            />
                            <Input
                              label="Window reason"
                              value={draft.window_reason}
                              onChange={event =>
                                setDraft(current => ({
                                  ...current,
                                  window_reason: event.target.value,
                                }))
                              }
                              hint="What work will happen in the window?"
                              required
                            />
                          </>
                        )}
                        {warning ? (
                          <Alert variant="warning" title="Lead time">
                            {warning}
                          </Alert>
                        ) : null}
                        {guard.length > 0 ? (
                          <Alert variant="error" title="Window guard">
                            <ul style={{ margin: 0, paddingLeft: spacing[5] }}>
                              {guard.map(item => (
                                <li key={item}>{item}</li>
                              ))}
                            </ul>
                          </Alert>
                        ) : null}
                        {jobs.length > 0 ? (
                          <div>
                            <p
                              style={{
                                margin: 0,
                                color: colours.darkNavy,
                                fontSize: typography.fontSize.sm,
                                fontWeight: typography.fontWeight.semibold,
                              }}
                            >
                              Jobs in this window
                            </p>
                            <ul style={{ margin: `${spacing[2]} 0 0`, paddingLeft: spacing[5] }}>
                              {jobs.map(job => (
                                <li key={`${job.job_code}-${job.scheduled_at}`}>
                                  {job.name} · {formatDateTime(job.scheduled_at)} · {job.status} ·{' '}
                                  {job.owner_role}
                                </li>
                              ))}
                            </ul>
                          </div>
                        ) : null}
                      </Stack>
                    </div>
                  ) : null}

                  <div>
                    <p
                      style={{
                        margin: `0 0 ${spacing[2]}`,
                        color: colours.darkNavy,
                        fontWeight: typography.fontWeight.semibold,
                      }}
                    >
                      Service components
                    </p>
                    <ToggleGroup
                      values={context.components.map(component => component.code)}
                      selected={draft.components}
                      onToggle={code =>
                        setDraft(current => ({
                          ...current,
                          components: current.components.includes(code)
                            ? current.components.filter(item => item !== code)
                            : [...current.components, code],
                        }))
                      }
                      labelFor={code => {
                        const component = context.components.find(item => item.code === code);
                        return component ? component.name : code;
                      }}
                    />
                  </div>

                  {draft.components.some(
                    code =>
                      context.components.find(component => component.code === code)?.is_external
                  ) ? (
                    <Input
                      label="External service note"
                      value={draft.external_service_note}
                      onChange={event =>
                        setDraft(current => ({
                          ...current,
                          external_service_note: event.target.value,
                        }))
                      }
                      hint="Name the external provider in plain words, as NF2.7 requires."
                      required
                    />
                  ) : null}

                  <div>
                    <p
                      style={{
                        margin: `0 0 ${spacing[2]}`,
                        color: colours.darkNavy,
                        fontWeight: typography.fontWeight.semibold,
                      }}
                    >
                      Portals
                    </p>
                    <ToggleGroup
                      values={NOTICE_PORTALS.map(portal => portal.value)}
                      selected={draft.portals}
                      onToggle={portal =>
                        setDraft(current => ({
                          ...current,
                          portals: current.portals.includes(portal)
                            ? current.portals.filter(item => item !== portal)
                            : [...current.portals, portal],
                        }))
                      }
                      labelFor={portal =>
                        NOTICE_PORTALS.find(item => item.value === portal)?.label || portal
                      }
                    />
                  </div>

                  <Stack gap={3}>
                    <Checkbox
                      label="Send a service message through the outbox"
                      description="Every email and SMS is queued in platform.outbox and dispatched by comms.dispatch_outbox()."
                      checked={draft.notify}
                      onChange={event =>
                        setDraft(current => ({ ...current, notify: event.target.checked }))
                      }
                    />
                    <Checkbox
                      label="Students can dismiss the strip"
                      checked={draft.dismissible}
                      onChange={event =>
                        setDraft(current => ({ ...current, dismissible: event.target.checked }))
                      }
                    />
                    <Checkbox
                      label="This wording describes a data breach"
                      description="The Data Protection Officer must clear it and the Academic Director must approve it before publication."
                      checked={draft.breach_wording}
                      onChange={event =>
                        setDraft(current => ({ ...current, breach_wording: event.target.checked }))
                      }
                    />
                    {draft.kind === 'planned_maintenance' ? (
                      <>
                        <Checkbox
                          label="Mark this as an emergency"
                          description="Emergency maintenance can start inside the lead time, but the reason is recorded and a second person still approves."
                          checked={draft.emergency}
                          onChange={event =>
                            setDraft(current => ({ ...current, emergency: event.target.checked }))
                          }
                        />
                        {draft.emergency ? (
                          <Input
                            label="Emergency reason"
                            value={draft.emergency_reason}
                            onChange={event =>
                              setDraft(current => ({
                                ...current,
                                emergency_reason: event.target.value,
                              }))
                            }
                            required
                          />
                        ) : null}
                      </>
                    ) : null}
                  </Stack>

                  <div style={{ display: 'flex', gap: spacing[2], flexWrap: 'wrap' }}>
                    <Button
                      size="lg"
                      loading={busy}
                      disabled={busy}
                      onClick={() => void createDraft()}
                    >
                      Save draft
                    </Button>
                    <Button
                      variant="ghost"
                      size="lg"
                      onClick={() => {
                        setShowCreate(false);
                        setFormErrors([]);
                        setGuard([]);
                      }}
                      disabled={busy}
                    >
                      Close
                    </Button>
                  </div>
                </Stack>
              </Card>
            ) : null}

            <div>
              <div
                style={{
                  display: 'flex',
                  justifyContent: 'space-between',
                  gap: spacing[3],
                  alignItems: 'center',
                  flexWrap: 'wrap',
                }}
              >
                <SectionTitle>Notice history</SectionTitle>
                <Button
                  variant="outline"
                  size="sm"
                  onClick={() => void load()}
                  disabled={busy || loading}
                >
                  Refresh
                </Button>
              </div>
              <Stack gap={4}>
                {notices.length === 0 ? (
                  <Card variant="outlined" padding="lg">
                    <p style={{ margin: 0, color: colours.darkNavy }}>
                      No notice has been created yet. Use “Create a notice” to draft the first one.
                    </p>
                  </Card>
                ) : (
                  notices.map(notice => (
                    <NoticeCard
                      key={notice.id}
                      notice={notice}
                      context={context}
                      userId={userId}
                      action={action}
                      setAction={setAction}
                      onAction={performAction}
                      audience={audiences[notice.id]}
                      onPreview={previewAudience}
                      busy={busy}
                    />
                  ))
                )}
              </Stack>
            </div>
          </Stack>
        </Container>
      </Section>
    </>
  );
}

import { holdsRole, requireStaffSession } from '@innovasci/auth/server';
import { Badge, Card, Field, Notice, SubmitButton } from '@/components/ui';
import { formatDate, formatDateTime, label } from '@/lib/format';
import {
  acknowledgeIncident,
  approveGate,
  openIncident,
  recordDrill,
  requestGate,
  resolveIncident,
  setReleaseWindow,
} from './actions';

export const dynamic = 'force-dynamic';

export default async function Ops({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { client, roles } = await requireStaffSession(['SystemAdmin', 'SuperAdmin', 'AcademicDirector']);
  const canApproveGates = holdsRole(roles, 'AcademicDirector') || holdsRole(roles, 'SuperAdmin');
  const canRunIncidents = holdsRole(roles, 'SystemAdmin') || holdsRole(roles, 'SuperAdmin');

  const [gates, applicationsOpen, offersOpen, incidents, backups, drills, alerts, windows] = await Promise.all([
    client.schema('ops').rpc('gate_status'),
    client.schema('ops').rpc('applications_open'),
    client.schema('ops').rpc('offers_open'),
    client.schema('ops').from('v_incidents_due').select('*').order('opened_at', { ascending: false }).limit(20),
    client.schema('ops').from('backup_runs').select('*').order('started_at', { ascending: false }).limit(10),
    client.schema('ops').from('restore_drills').select('*').order('ran_at', { ascending: false }).limit(5),
    client.schema('ops').from('alert_rules').select('*').order('code'),
    client.schema('ops').from('release_windows').select('*').order('starts_at', { ascending: false }).limit(10),
  ]);

  const gateRows = (gates.data ?? []) as {
    code: string;
    name: string;
    passed: boolean;
    due_on: string | null;
    interim_rule: string;
  }[];

  return (
    <>
      <h1>Operations and launch gates</h1>
      <p className="lede">
        A gate passes only when one of the Academic Director or the Founder asks and the other confirms. Applications
        open on the gates, never on a date.
      </p>
      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}

      <Card title="Opening rule">
        <p>
          Applications:{' '}
          <Badge tone={applicationsOpen.data ? 'ok' : 'warn'}>{applicationsOpen.data ? 'open' : 'closed'}</Badge> ·
          Offers: <Badge tone={offersOpen.data ? 'ok' : 'warn'}>{offersOpen.data ? 'open' : 'closed'}</Badge>
        </p>
        <p className="small">Applications need L1, L3, L5, L6, L7, L8a, L9 and W1. Offers also need L8c.</p>
      </Card>

      <Card title="Gates">
        <table>
          <thead>
            <tr>
              <th>Gate</th>
              <th>Step</th>
              <th>State</th>
              <th>Due</th>
              <th>Interim rule</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {gateRows.map((gate) => (
              <tr key={gate.code}>
                <td>{gate.code}</td>
                <td>{gate.name}</td>
                <td>
                  <Badge tone={gate.passed ? 'ok' : 'warn'}>{gate.passed ? 'passed' : 'open'}</Badge>
                </td>
                <td>{gate.due_on ? formatDate(gate.due_on) : '—'}</td>
                <td className="small">{gate.interim_rule}</td>
                <td>
                  {canApproveGates && !gate.passed ? (
                    <div className="row">
                      <form action={requestGate}>
                        <input type="hidden" name="code" value={gate.code} />
                        <input type="hidden" name="evidence" value="Asked from the operations page" />
                        <SubmitButton quiet>Ask</SubmitButton>
                      </form>
                      <form action={approveGate}>
                        <input type="hidden" name="code" value={gate.code} />
                        <SubmitButton quiet>Confirm</SubmitButton>
                      </form>
                    </div>
                  ) : null}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </Card>

      <Card title="Incidents">
        {canRunIncidents ? (
          <form action={openIncident} className="stack">
            <Field
              label="Severity"
              name="severity"
              options={[
                { value: 'P1', label: 'P1 — platform or exams unavailable' },
                { value: 'P2', label: 'P2 — a service degraded' },
                { value: 'P3', label: 'P3 — single user' },
                { value: 'P4', label: 'P4 — question' },
              ]}
            />
            <label className="field">
              What happened
              <textarea name="summary" rows={3} required />
            </label>
            <SubmitButton>Open incident</SubmitButton>
          </form>
        ) : null}

        <table>
          <thead>
            <tr>
              <th>Reference</th>
              <th>Severity</th>
              <th>Opened</th>
              <th>Acknowledged</th>
              <th>Review due</th>
              <th>State</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {(incidents.data ?? []).map((row) => (
              <tr key={row.reference as string}>
                <td>{row.reference as string}</td>
                <td>
                  <Badge tone={row.severity === 'P1' ? 'danger' : 'warn'}>{row.severity as string}</Badge>
                </td>
                <td>{formatDateTime(row.opened_at as string)}</td>
                <td>
                  {row.acknowledged_at ? (
                    formatDateTime(row.acknowledged_at as string)
                  ) : row.p1_ack_late ? (
                    <Badge tone="danger">late</Badge>
                  ) : (
                    'not yet'
                  )}
                </td>
                <td>{row.postmortem_due_on ? formatDate(row.postmortem_due_on as string) : '—'}</td>
                <td>{label(row.status as string)}</td>
                <td>
                  {canRunIncidents ? (
                    <div className="row">
                      <form action={acknowledgeIncident}>
                        <input type="hidden" name="reference" value={row.reference as string} />
                        <SubmitButton quiet>Acknowledge</SubmitButton>
                      </form>
                      <form action={resolveIncident}>
                        <input type="hidden" name="reference" value={row.reference as string} />
                        <SubmitButton quiet>Resolve</SubmitButton>
                      </form>
                    </div>
                  ) : null}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </Card>

      <Card title="Backups and restore drills">
        <p className="small">Targets: recover within 4 hours, lose at most 1 hour of data.</p>
        <ul>
          {(backups.data ?? []).map((row) => (
            <li key={row.id as string} className="row">
              <span>{label(row.kind as string)}</span>
              <Badge tone={row.status === 'ok' ? 'ok' : row.status === 'failed' ? 'danger' : 'warn'}>
                {row.status as string}
              </Badge>
              <span className="small">{formatDateTime((row.finished_at ?? row.started_at) as string)}</span>
            </li>
          ))}
        </ul>
        <ul>
          {(drills.data ?? []).map((row) => (
            <li key={row.id as string} className="row">
              <span>
                {formatDate(row.ran_at as string)} · {row.rto_minutes as number} minutes to recover,{' '}
                {row.rpo_minutes as number} minutes of data lost
              </span>
              <Badge tone={row.passed ? 'ok' : 'danger'}>{row.passed ? 'passed' : 'failed'}</Badge>
            </li>
          ))}
        </ul>
        <form action={recordDrill} className="stack">
          <Field label="Minutes to recover" name="rto" type="number" required />
          <Field label="Minutes of data lost" name="rpo" type="number" required />
          <Field label="Evidence reference" name="evidence" required />
          <SubmitButton>Record a drill</SubmitButton>
        </form>
      </Card>

      <Card title="Release freeze">
        <p className="small">A release is refused inside a freeze or in the 24 hours before a level run starts.</p>
        <ul>
          {(windows.data ?? []).map((row) => (
            <li key={row.id as string}>
              {formatDateTime(row.starts_at as string)} → {formatDateTime(row.ends_at as string)} ·{' '}
              {row.reason as string}
            </li>
          ))}
        </ul>
        <form action={setReleaseWindow} className="stack">
          <Field label="Starts" name="starts" type="datetime-local" required />
          <Field label="Ends" name="ends" type="datetime-local" required />
          <Field label="Reason" name="reason" required />
          <SubmitButton>Set a freeze</SubmitButton>
        </form>
      </Card>

      <Card title="Alerts">
        <table>
          <thead>
            <tr>
              <th>Alert</th>
              <th>Metric</th>
              <th>Threshold</th>
              <th>Severity</th>
              <th>Owner</th>
            </tr>
          </thead>
          <tbody>
            {(alerts.data ?? []).map((row) => (
              <tr key={row.code as string}>
                <td>{row.code as string}</td>
                <td>{row.metric as string}</td>
                <td>{row.threshold as string}</td>
                <td>{row.severity as string}</td>
                <td>{label(row.owner_role as string)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </Card>
    </>
  );
}

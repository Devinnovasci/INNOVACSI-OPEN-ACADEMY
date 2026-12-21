import { holdsRole, requireStaffSession } from '@innovasci/auth/server';
import { PANEL_TYPES, RECUSAL_REASONS } from '@innovasci/schema-types';
import { createDelegation, createPanel, decidePanel, declareRecusal, endDelegation } from '../actions';
import { Badge, Card, Field, Notice, SubmitButton } from '@/components/ui';
import { formatDate, label } from '@/lib/format';

export const dynamic = 'force-dynamic';

export default async function Governance({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { client, roles, user } = await requireStaffSession(['AcademicDirector', 'SuperAdmin', 'Registrar', 'CurriculumQualityLead', 'ProgrammeLead']);
  const isDirector = holdsRole(roles, 'AcademicDirector');

  const [panels, delegations, recusals, decisionTypes, leads, profiles] = await Promise.all([
    client.schema('core').from('v_panels').select('*').order('created_at', { ascending: false }).limit(50),
    client.schema('core').from('v_delegations').select('*').order('starts_on', { ascending: false }).limit(50),
    client.schema('core').from('recusals').select('id, user_id, case_ref, reason, at').order('at', { ascending: false }).limit(50),
    client.schema('core').from('decision_types').select('code, label, delegable').eq('delegable', true),
    client.schema('core').from('v_active_assignments').select('user_id, display_name, role_type').eq('role_type', 'ProgrammeLead'),
    client.schema('core').from('profiles').select('user_id, display_name').order('display_name').limit(100),
  ]);

  const staffOptions = (profiles.data ?? []).map((p) => ({
    value: p.user_id as string,
    label: p.display_name as string,
  }));
  const panelTypeOptions = PANEL_TYPES.map((type) => ({ value: type, label: label(type) }));
  const recusalOptions = RECUSAL_REASONS.map((reason) => ({ value: reason, label: label(reason) }));
  const decisionOptions = (decisionTypes.data ?? []).map((d) => ({
    value: d.code as string,
    label: d.label as string,
  }));
  const leadOptions = (leads.data ?? []).map((l) => ({
    value: l.user_id as string,
    label: l.display_name as string,
  }));

  return (
    <>
      <h1>Governance</h1>
      <p className="lede">
        Panels, recusal and delegation (D79). Expulsion and programme approval stay with the Academic Director
        personally, and anyone who taught, marked, moderated, investigated or recommended on a case cannot sit on
        its panel.
      </p>

      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}

      <Card title="Panels">
        <table>
          <thead>
            <tr>
              <th>Case</th>
              <th>Type</th>
              <th>Chair</th>
              <th>Members</th>
              <th>Status</th>
              <th>Decide</th>
            </tr>
          </thead>
          <tbody>
            {(panels.data ?? []).map((panel) => (
              <tr key={panel.id as string}>
                <td className="mono">{panel.case_ref as string}</td>
                <td>{label(panel.panel_type as string)}</td>
                <td>{panel.chair_name as string}</td>
                <td>{panel.member_count as number}</td>
                <td>
                  <Badge tone={panel.status === 'open' ? 'warn' : 'ok'}>{label(panel.status as string)}</Badge>
                </td>
                <td>
                  {panel.status === 'open' ? (
                    <form action={decidePanel} className="inline">
                      <input type="hidden" name="panelId" value={panel.id as string} />
                      <input name="outcome" aria-label="Panel outcome" placeholder="Outcome" required />
                      <input name="notes" aria-label="Panel notes" placeholder="Notes" />
                      <SubmitButton quiet>Record</SubmitButton>
                    </form>
                  ) : (
                    <span className="small muted">{label(panel.outcome as string)}</span>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        {(panels.data ?? []).length === 0 ? <p className="muted">No panels yet.</p> : null}
      </Card>

      {isDirector ? (
        <Card title="Create a panel">
          <form action={createPanel} className="inline">
            <Field label="Case reference" name="caseRef" required />
            <Field label="Panel type" name="panelType" options={panelTypeOptions} required />
            <Field label="Chair" name="chairId" options={staffOptions} required />
            <Field label="Member 1" name="member1" options={staffOptions} required />
            <Field label="Member 2" name="member2" options={staffOptions} required />
            <SubmitButton>Create panel</SubmitButton>
          </form>
        </Card>
      ) : null}

      <Card title="Declare a recusal">
        <form action={declareRecusal} className="inline">
          <Field label="Case reference" name="caseRef" required />
          <Field label="Reason" name="reason" options={recusalOptions} required />
          <Field label="Person (blank for yourself)" name="userId" options={[{ value: '', label: 'Myself' }, ...staffOptions]} />
          <SubmitButton>Record recusal</SubmitButton>
        </form>
        <table style={{ marginTop: 16 }}>
          <thead>
            <tr>
              <th>Case</th>
              <th>Person</th>
              <th>Reason</th>
              <th>Recorded</th>
            </tr>
          </thead>
          <tbody>
            {(recusals.data ?? []).map((row) => (
              <tr key={row.id as string}>
                <td className="mono">{row.case_ref as string}</td>
                <td className="mono small">{row.user_id as string}</td>
                <td>{label(row.reason as string)}</td>
                <td className="small">{formatDate(row.at as string)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </Card>

      <Card title="Delegations">
        <table>
          <thead>
            <tr>
              <th>Decision</th>
              <th>From</th>
              <th>To</th>
              <th>Period</th>
              <th>Status</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {(delegations.data ?? []).map((row) => (
              <tr key={row.id as string}>
                <td>{row.decision_label as string}</td>
                <td>{row.from_name as string}</td>
                <td>{row.to_name as string}</td>
                <td className="small">
                  {formatDate(row.starts_on as string)} – {formatDate(row.ends_on as string)}
                </td>
                <td>
                  <Badge tone={row.status === 'active' ? 'ok' : undefined}>{label(row.status as string)}</Badge>
                </td>
                <td>
                  {row.status === 'active' ? (
                    <form action={endDelegation} className="inline">
                      <input type="hidden" name="delegationId" value={row.id as string} />
                      <input name="reason" aria-label="Reason for the delegation" placeholder="Reason" required />
                      <SubmitButton quiet>End</SubmitButton>
                    </form>
                  ) : null}
                </td>
              </tr>
            ))}
          </tbody>
        </table>

        {isDirector ? (
          <form action={createDelegation} className="inline" style={{ marginTop: 16 }}>
            <Field label="Decision type" name="decisionType" options={decisionOptions} required />
            <Field label="Delegate (Programme Lead)" name="toUser" options={leadOptions} required />
            <Field label="From" name="startsOn" type="date" required />
            <Field label="To" name="endsOn" type="date" required />
            <Field label="Reason" name="reason" required />
            <SubmitButton>Delegate</SubmitButton>
          </form>
        ) : null}
        <p className="small muted" style={{ marginTop: 12 }}>
          Signed in as <span className="mono">{user.id}</span>. Expulsion and programme approval never appear here:
          they cannot be delegated.
        </p>
      </Card>
    </>
  );
}

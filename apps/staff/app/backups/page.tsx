import { holdsRole, requireStaffSession } from '@innovasci/auth/server';
import { ORG_UNIT_TYPES, ROLE_TYPES } from '@innovasci/schema-types';
import { endActing, setOnCall, setRoleBackup, startActing } from '../actions';
import { Badge, Card, Field, Notice, SubmitButton } from '@/components/ui';
import { formatDate, formatDateTime, label } from '@/lib/format';

export const dynamic = 'force-dynamic';

export default async function Backups({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { client, roles } = await requireStaffSession(['SuperAdmin', 'SystemAdmin', 'AcademicDirector']);
  const isSuperAdmin = holdsRole(roles, 'SuperAdmin');
  const isSystemAdmin = holdsRole(roles, 'SystemAdmin');

  const [backups, acting, onCall, units, staff] = await Promise.all([
    client.schema('core').from('v_role_backups').select('*').limit(100),
    client.schema('core').from('role_assignments').select('id, user_id, role_type, status, scope_start_date, scope_end_date, acting_for').eq('status', 'acting'),
    client.schema('core').from('v_on_call_status').select('*').limit(5),
    client.schema('core').from('org_units').select('id, unit_type, code').eq('status', 'active').order('unit_type'),
    client.schema('core').from('profiles').select('user_id, display_name').eq('account_kind', 'staff').order('display_name').limit(100),
  ]);

  const staffOptions = (staff.data ?? []).map((p) => ({ value: p.user_id as string, label: p.display_name as string }));
  const roleOptions = ROLE_TYPES.map((role) => ({ value: role, label: label(role) }));
  const unitTypeOptions = ORG_UNIT_TYPES.map((type) => ({ value: type, label: label(type) }));
  const unitOptions = (units.data ?? []).map((u) => ({
    value: u.id as string,
    label: `${label(u.unit_type as string)} · ${u.code as string}`,
  }));
  const alert = (onCall.data ?? []).some((row) => row.alert === true) || (onCall.data ?? []).length === 0;

  return (
    <>
      <h1>Backups, acting cover and on-call</h1>
      <p className="lede">
        Every staff role has a named backup, reviewed by the Academic Director at each intake. Acting cover goes to
        that backup, is time-boxed, and is logged with its start, end and reason (D101).
      </p>

      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}

      <Card title={alert ? 'On-call cover is below the minimum' : 'On-call cover'}>
        {alert ? <Notice kind="error">Fewer than two people are named on call. This is a red alert (D101, Launch Gate L9).</Notice> : null}
        <table>
          <thead>
            <tr>
              <th>From</th>
              <th>To</th>
              <th>Primary</th>
              <th>Backup</th>
            </tr>
          </thead>
          <tbody>
            {(onCall.data ?? []).map((row) => (
              <tr key={row.id as string}>
                <td className="small">{formatDateTime(row.starts_at as string)}</td>
                <td className="small">{formatDateTime(row.ends_at as string)}</td>
                <td>{row.primary_name as string}</td>
                <td>{row.backup_name as string}</td>
              </tr>
            ))}
          </tbody>
        </table>
        {isSystemAdmin ? (
          <form action={setOnCall} className="inline" style={{ marginTop: 16 }}>
            <Field label="Starts" name="startsAt" type="datetime-local" required />
            <Field label="Ends" name="endsAt" type="datetime-local" required />
            <Field label="Primary (System Admin)" name="primaryUser" options={staffOptions} required />
            <Field label="Backup (System Admin)" name="backupUser" options={staffOptions} required />
            <SubmitButton>Set rota</SubmitButton>
          </form>
        ) : null}
      </Card>

      <Card title="Named backups">
        <table>
          <thead>
            <tr>
              <th>Role</th>
              <th>Scope</th>
              <th>Holder</th>
              <th>Backup</th>
              <th>Reviewed</th>
            </tr>
          </thead>
          <tbody>
            {(backups.data ?? []).map((row) => (
              <tr key={row.id as string}>
                <td>{label(row.role_type as string)}</td>
                <td className="small">
                  {label(row.org_unit_type as string)} · {row.org_unit_name as string}
                </td>
                <td>{row.primary_name as string}</td>
                <td>{row.backup_name as string}</td>
                <td className="small">{formatDate(row.reviewed_at as string)}</td>
              </tr>
            ))}
          </tbody>
        </table>
        {(backups.data ?? []).length === 0 ? <p className="muted">No backup recorded yet.</p> : null}

        {isSuperAdmin ? (
          <form action={setRoleBackup} className="inline" style={{ marginTop: 16 }}>
            <Field label="Role" name="roleType" options={roleOptions} required />
            <Field label="Scope type" name="orgUnitType" options={unitTypeOptions} required />
            <Field label="Scope unit" name="orgUnitId" options={unitOptions} required />
            <Field label="Holder" name="primaryUser" options={staffOptions} required />
            <Field label="Backup (must hold the role)" name="backupUser" options={staffOptions} required />
            <SubmitButton>Record backup</SubmitButton>
          </form>
        ) : null}
      </Card>

      <Card title="Acting cover in force">
        <table>
          <thead>
            <tr>
              <th>Role</th>
              <th>Acting person</th>
              <th>Covering</th>
              <th>Period</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {(acting.data ?? []).map((row) => (
              <tr key={row.id as string}>
                <td>{label(row.role_type as string)}</td>
                <td className="mono small">{row.user_id as string}</td>
                <td className="mono small">{(row.acting_for as string) ?? '—'}</td>
                <td className="small">
                  {formatDate(row.scope_start_date as string)} – {formatDate(row.scope_end_date as string)}
                </td>
                <td>
                  <form action={endActing} className="inline">
                    <input type="hidden" name="assignmentId" value={row.id as string} />
                    <input name="reason" aria-label="Reason for the acting assignment" placeholder="Reason" required />
                    <SubmitButton quiet>End</SubmitButton>
                  </form>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        {(acting.data ?? []).length === 0 ? <Badge tone="ok">No acting cover</Badge> : null}

        <form action={startActing} className="inline" style={{ marginTop: 16 }}>
          <Field label="Role" name="roleType" options={roleOptions} required />
          <Field label="Scope type" name="orgUnitType" options={unitTypeOptions} required />
          <Field label="Scope unit" name="orgUnitId" options={unitOptions} required />
          <Field label="Backup holder" name="backupUser" options={staffOptions} required />
          <Field label="From" name="startsOn" type="date" required />
          <Field label="To" name="endsOn" type="date" required />
          <Field label="Reason" name="reason" required />
          <Field label="Approval reference (Super Admin cover only)" name="approvalRef" />
          <SubmitButton>Issue acting cover</SubmitButton>
        </form>
      </Card>
    </>
  );
}

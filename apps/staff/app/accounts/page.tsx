import { requireStaffSession, holdsRole } from '@innovasci/auth/server';
import { ORG_UNIT_TYPES, ROLE_TYPES } from '@innovasci/schema-types';
import { assignRole, inviteStaff, revokeRole } from '../actions';
import { Badge, Card, Field, Notice, SubmitButton } from '@/components/ui';
import { formatDate, label } from '@/lib/format';

export const dynamic = 'force-dynamic';

export default async function Accounts({
  searchParams,
}: {
  searchParams: { ok?: string; error?: string };
}) {
  const { client, roles } = await requireStaffSession(['SuperAdmin', 'Support', 'Registrar', 'AcademicDirector']);
  const isSuperAdmin = holdsRole(roles, 'SuperAdmin');

  const [profiles, assignments, units] = await Promise.all([
    client.schema('core').from('profiles').select('user_id, display_name, email, account_kind, status, student_id').order('display_name').limit(100),
    client.schema('core').from('v_active_assignments').select('id, user_id, display_name, role_type, org_unit_type, org_unit_name, status, scope_end_date').order('display_name').limit(100),
    client.schema('core').from('org_units').select('id, unit_type, code, name').eq('status', 'active').order('unit_type'),
  ]);

  const unitOptions = (units.data ?? []).map((unit) => ({
    value: unit.id as string,
    label: `${label(unit.unit_type as string)} · ${unit.code}`,
  }));
  const roleOptions = ROLE_TYPES.map((role) => ({ value: role, label: label(role) }));
  const unitTypeOptions = ORG_UNIT_TYPES.map((type) => ({ value: type, label: label(type) }));
  const profileOptions = (profiles.data ?? []).map((profile) => ({
    value: profile.user_id as string,
    label: `${profile.display_name} (${profile.email})`,
  }));

  return (
    <>
      <h1>Accounts and roles</h1>
      <p className="lede">
        Every role is granted with a scope and, where the role is time-boxed, an end date. The database refuses an
        Instructor assignment without one (D25, D100).
      </p>

      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}

      {isSuperAdmin ? (
        <Card title="Invite a staff member">
          <form action={inviteStaff} className="inline">
            <Field label="Email" name="email" type="email" required />
            <Field label="Display name" name="displayName" required />
            <Field label="Role" name="roleType" options={roleOptions} required />
            <Field label="Scope type" name="orgUnitType" options={unitTypeOptions} required />
            <Field label="Scope unit" name="orgUnitId" options={unitOptions} required />
            <Field label="End date (time-boxed roles)" name="scopeEndDate" type="date" />
            <Field label="Reason" name="reason" />
            <SubmitButton>Send invitation</SubmitButton>
          </form>
          <p className="small muted" style={{ marginTop: 12 }}>
            The invitation is created by the staff-invite Edge Function, which is the only component that holds
            the service role key. The account stays invited until a verified second factor exists.
          </p>
        </Card>
      ) : null}

      <Card title="Accounts">
        <table>
          <thead>
            <tr>
              <th>Name</th>
              <th>Email</th>
              <th>Kind</th>
              <th>Student ID</th>
              <th>Status</th>
            </tr>
          </thead>
          <tbody>
            {(profiles.data ?? []).map((profile) => (
              <tr key={profile.user_id as string}>
                <td>{profile.display_name as string}</td>
                <td className="small">{profile.email as string}</td>
                <td>{label(profile.account_kind as string)}</td>
                <td className="mono">{(profile.student_id as string) ?? '—'}</td>
                <td>
                  <Badge tone={profile.status === 'active' ? 'ok' : profile.status === 'invited' ? 'warn' : undefined}>
                    {label(profile.status as string)}
                  </Badge>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </Card>

      <Card title="Assignments in force">
        <table>
          <thead>
            <tr>
              <th>Person</th>
              <th>Role</th>
              <th>Scope</th>
              <th>Status</th>
              <th>Ends</th>
              {isSuperAdmin ? <th>Revoke</th> : null}
            </tr>
          </thead>
          <tbody>
            {(assignments.data ?? []).map((assignment) => (
              <tr key={assignment.id as string}>
                <td>{assignment.display_name as string}</td>
                <td>{label(assignment.role_type as string)}</td>
                <td className="small">
                  {label(assignment.org_unit_type as string)} · {assignment.org_unit_name as string}
                </td>
                <td>
                  <Badge tone={assignment.status === 'acting' ? 'warn' : 'ok'}>{label(assignment.status as string)}</Badge>
                </td>
                <td>{formatDate(assignment.scope_end_date as string | null)}</td>
                {isSuperAdmin ? (
                  <td>
                    <form action={revokeRole} className="inline">
                      <input type="hidden" name="assignmentId" value={assignment.id as string} />
                      <input name="reason" aria-label="Reason for the role change" placeholder="Reason" required />
                      <SubmitButton quiet>Revoke</SubmitButton>
                    </form>
                  </td>
                ) : null}
              </tr>
            ))}
          </tbody>
        </table>
      </Card>

      {isSuperAdmin ? (
        <Card title="Assign a role">
          <form action={assignRole} className="inline">
            <Field label="Person" name="userId" options={profileOptions} required />
            <Field label="Role" name="roleType" options={roleOptions} required />
            <Field label="Scope type" name="orgUnitType" options={unitTypeOptions} required />
            <Field label="Scope unit" name="orgUnitId" options={unitOptions} required />
            <Field label="Start" name="scopeStartDate" type="date" />
            <Field label="End" name="scopeEndDate" type="date" />
            <Field label="Reason" name="reason" />
            <SubmitButton>Assign</SubmitButton>
          </form>
        </Card>
      ) : null}
    </>
  );
}

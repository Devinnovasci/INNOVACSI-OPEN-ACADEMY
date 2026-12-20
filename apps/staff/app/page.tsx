import Link from 'next/link';
import { requireStaffSession } from '@innovasci/auth/server';
import { Badge, Card, Stat } from '@/components/ui';
import { formatDateTime, label } from '@/lib/format';

export const dynamic = 'force-dynamic';

export default async function Overview() {
  const { client, profile, roles } = await requireStaffSession();

  const [accounts, assignments, tasks, capacity, onCall, recentAudit] = await Promise.all([
    client.schema('core').from('profiles').select('user_id', { count: 'exact', head: true }),
    client.schema('core').from('v_active_assignments').select('id', { count: 'exact', head: true }),
    client.schema('ops').from('tasks').select('id', { count: 'exact', head: true }).eq('status', 'open'),
    client.schema('core').from('v_capacity_status').select('measure_key, latest_trigger_met'),
    client.schema('core').from('v_on_call_status').select('alert').limit(1).maybeSingle(),
    client.schema('audit').from('v_recent').select('at, action, entity_type, acting_role').limit(8),
  ]);

  const metTriggers = (capacity.data ?? []).filter((row) => row.latest_trigger_met === true).length;
  const alert = onCall.data?.alert === true;

  return (
    <>
      <h1>Overview</h1>
      <p className="lede">
        Signed in as {profile.display_name}. Roles in force: {roles.map((r) => label(r.role_type)).join(', ')}.
      </p>

      <div className="grid">
        <Stat label="Accounts" value={accounts.count ?? 0} />
        <Stat label="Assignments in force" value={assignments.count ?? 0} />
        <Stat label="Open tasks" value={tasks.count ?? 0} />
        <Stat label="Capacity triggers met" value={metTriggers} alert={metTriggers > 0} />
        <Stat label="On-call cover" value={alert ? 'Below minimum' : 'Covered'} alert={alert} />
      </div>

      <Card title="Recent audit entries" actions={<Link href="/audit">Open the log</Link>}>
        {recentAudit.data && recentAudit.data.length > 0 ? (
          <table>
            <thead>
              <tr>
                <th>When</th>
                <th>Action</th>
                <th>Entity</th>
                <th>Acting role</th>
              </tr>
            </thead>
            <tbody>
              {recentAudit.data.map((row) => (
                <tr key={`${row.at}-${row.action}`}>
                  <td>{formatDateTime(row.at as string)}</td>
                  <td className="mono">{row.action as string}</td>
                  <td>{row.entity_type as string}</td>
                  <td>{row.acting_role ? <Badge>{label(row.acting_role as string)}</Badge> : '—'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        ) : (
          <p className="muted">No entries yet, or your role does not read the audit log.</p>
        )}
      </Card>
    </>
  );
}

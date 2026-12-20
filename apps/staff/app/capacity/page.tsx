import { requireStaffSession } from '@innovasci/auth/server';
import { recordCapacity } from '../actions';
import { Badge, Card, Field, Notice, SubmitButton } from '@/components/ui';
import { formatDateTime, label } from '@/lib/format';

export const dynamic = 'force-dynamic';

export default async function Capacity({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { client } = await requireStaffSession(['AcademicDirector', 'SuperAdmin', 'FinanceOfficer', 'Registrar']);

  const [status, tasks] = await Promise.all([
    client.schema('core').from('v_capacity_status').select('*').order('role_type'),
    client.schema('ops').from('tasks').select('id, title, owner_role, due_at, status, source').eq('status', 'open').order('due_at').limit(50),
  ]);

  const roleTypes = Array.from(new Set((status.data ?? []).map((row) => row.role_type as string)));
  const measures = (status.data ?? []).map((row) => ({
    value: row.measure_key as string,
    label: `${label(row.role_type as string)} · ${label((row.measure_key as string).replace('capacity.', ''))}`,
  }));

  return (
    <>
      <h1>Capacity triggers</h1>
      <p className="lede">
        Each role has a measure and a trigger, held as data. When a trigger is met the Academic Director and the
        Finance Officer receive a task with a decision deadline (D108).
      </p>

      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}

      <Card title="Triggers">
        <table>
          <thead>
            <tr>
              <th>Role</th>
              <th>Measure</th>
              <th>Trigger</th>
              <th>Latest</th>
              <th>State</th>
              <th>Action</th>
            </tr>
          </thead>
          <tbody>
            {(status.data ?? []).map((row) => (
              <tr key={`${row.role_type}-${row.measure_key}`}>
                <td>{label(row.role_type as string)}</td>
                <td className="small">{label((row.measure_key as string).replace('capacity.', ''))}</td>
                <td className="mono">
                  {row.comparison === 'greater_than' ? '>' : '≥'} {row.trigger_value as number}
                </td>
                <td className="mono">{(row.latest_value as number | null) ?? '—'}</td>
                <td>
                  {row.latest_trigger_met === null ? (
                    <Badge>No snapshot</Badge>
                  ) : row.latest_trigger_met ? (
                    <Badge tone="danger">Met</Badge>
                  ) : (
                    <Badge tone="ok">Within limit</Badge>
                  )}
                </td>
                <td className="small">{row.action as string}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </Card>

      <Card title="Record a measure">
        <form action={recordCapacity} className="inline">
          <Field label="Role" name="roleType" options={roleTypes.map((r) => ({ value: r, label: label(r) }))} required />
          <Field label="Measure" name="measureKey" options={measures} required />
          <Field label="Value" name="value" type="number" step="0.01" required />
          <Field label="Intake" name="intakeRef" placeholder="2027-01" />
          <Field label="Notes" name="notes" />
          <SubmitButton>Record</SubmitButton>
        </form>
      </Card>

      <Card title="Open tasks">
        <table>
          <thead>
            <tr>
              <th>Task</th>
              <th>Owner role</th>
              <th>Source</th>
              <th>Due</th>
            </tr>
          </thead>
          <tbody>
            {(tasks.data ?? []).map((task) => (
              <tr key={task.id as string}>
                <td>{task.title as string}</td>
                <td>{label(task.owner_role as string)}</td>
                <td className="small">{label(task.source as string)}</td>
                <td className="small">{formatDateTime(task.due_at as string)}</td>
              </tr>
            ))}
          </tbody>
        </table>
        {(tasks.data ?? []).length === 0 ? <p className="muted">No open task for your role.</p> : null}
      </Card>
    </>
  );
}

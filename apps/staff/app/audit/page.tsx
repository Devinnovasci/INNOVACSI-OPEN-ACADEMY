import { requireStaffSession } from '@innovasci/auth/server';
import { Badge, Card } from '@/components/ui';
import { formatDateTime, label } from '@/lib/format';

export const dynamic = 'force-dynamic';

export default async function Audit({
  searchParams,
}: {
  searchParams: { action?: string };
}) {
  const { client, roles } = await requireStaffSession(['SuperAdmin', 'FinanceOfficer', 'DataProtectionOfficer']);

  let query = client
    .schema('audit')
    .from('v_recent')
    .select('id, at, action, entity_type, entity_id, acting_role, actor_user_id')
    .order('at', { ascending: false })
    .limit(200);

  if (searchParams.action) query = query.ilike('action', `%${searchParams.action}%`);

  const { data, error } = await query;

  return (
    <>
      <h1>Audit log</h1>
      <p className="lede">
        Append-only. Updates and deletes are refused by a trigger, and only the Super Admin, the Finance Officer
        and the Data Protection Officer may read it (Master Prompt §5.9).
      </p>

      <Card title={`Latest entries · ${roles.map((r) => label(r.role_type)).join(', ')}`}>
        <form className="inline" style={{ marginBottom: 16 }}>
          <label className="field">
            Action contains
            <input name="action" defaultValue={searchParams.action ?? ''} placeholder="role.assigned" />
          </label>
          <button type="submit" className="quiet">
            Filter
          </button>
        </form>

        {error ? <p className="notice error">{error.message}</p> : null}

        <table>
          <thead>
            <tr>
              <th>When</th>
              <th>Action</th>
              <th>Entity</th>
              <th>Acting role</th>
              <th>Actor</th>
            </tr>
          </thead>
          <tbody>
            {(data ?? []).map((row) => (
              <tr key={row.id as string}>
                <td className="small">{formatDateTime(row.at as string)}</td>
                <td className="mono">{row.action as string}</td>
                <td className="small">
                  {row.entity_type as string}
                  {row.entity_id ? <span className="mono"> · {row.entity_id as string}</span> : null}
                </td>
                <td>{row.acting_role ? <Badge>{label(row.acting_role as string)}</Badge> : '—'}</td>
                <td className="mono small">{(row.actor_user_id as string) ?? 'system'}</td>
              </tr>
            ))}
          </tbody>
        </table>
        {(data ?? []).length === 0 ? <p className="muted">No entries match.</p> : null}
      </Card>
    </>
  );
}

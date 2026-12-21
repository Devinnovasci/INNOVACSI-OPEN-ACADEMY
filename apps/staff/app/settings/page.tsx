import { holdsAnyRole, requireStaffSession } from '@innovasci/auth/server';
import { updateSetting } from '../actions';
import { Card, Notice, SubmitButton } from '@/components/ui';
import { formatDateTime, label, settingValue } from '@/lib/format';

export const dynamic = 'force-dynamic';

export default async function Settings({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { client, roles } = await requireStaffSession();

  const { data: rows, error } = await client
    .schema('core')
    .from('v_settings')
    .select('*')
    .order('key');

  const myRoles = roles.map((r) => r.role_type);
  const namespaces = Array.from(new Set((rows ?? []).map((row) => (row.key as string).split('.')[0])));

  return (
    <>
      <h1>Settings</h1>
      <p className="lede">
        Every figure lives here, owned by a role, and a change takes effect without a deployment. The database
        validates the value and writes the change to the audit log and the settings history.
      </p>

      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}
      {error ? <Notice kind="error">{error.message}</Notice> : null}

      {namespaces.map((namespace) => {
        const group = (rows ?? []).filter((row) => (row.key as string).startsWith(`${namespace}.`));
        const owner = group[0]?.owner_role as string | undefined;
        const mayEdit = owner ? holdsAnyRole(roles, [owner as never]) : false;

        return (
          <Card key={namespace} title={`${label(namespace)} · owner ${owner ? label(owner) : '—'}`}>
            <table>
              <thead>
                <tr>
                  <th>Key</th>
                  <th>Value</th>
                  <th>Default</th>
                  <th>Changed</th>
                  <th>Change</th>
                </tr>
              </thead>
              <tbody>
                {group.map((row) => (
                  <tr key={row.key as string}>
                    <td>
                      <div className="mono">{row.key as string}</div>
                      <div className="small muted">{row.description as string}</div>
                    </td>
                    <td className="mono">{settingValue(row.value)}</td>
                    <td className="mono small muted">{settingValue(row.default_value)}</td>
                    <td className="small">
                      {row.changed_from_default ? formatDateTime(row.changed_at as string) : 'Default'}
                    </td>
                    <td>
                      {mayEdit ? (
                        <form action={updateSetting} className="inline">
                          <input type="hidden" name="key" value={row.key as string} />
                          <input name="value" aria-label={`New value for ${row.key}`} defaultValue={settingValue(row.value)} required />
                          <input name="reason" aria-label="Reason for the change" placeholder="Reason" />
                          <SubmitButton quiet>Save</SubmitButton>
                        </form>
                      ) : (
                        <span className="small muted">Owned by {label(row.owner_role as string)}</span>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </Card>
        );
      })}

      <p className="small muted">
        Your roles: {myRoles.map((role) => label(role)).join(', ')}. A value outside its allowed range is refused
        with the reason shown above.
      </p>
    </>
  );
}

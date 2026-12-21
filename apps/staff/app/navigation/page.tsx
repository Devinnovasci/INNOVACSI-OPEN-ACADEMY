import { requireStaffSession } from '@innovasci/auth/server';
import { Badge, Card, PageHeader, Table } from '@innovasci/ui';
import { label } from '@/lib/format';

export const dynamic = 'force-dynamic';

export default async function Navigation() {
  const { client } = await requireStaffSession(['SuperAdmin']);
  const { data: items } = await client
    .schema('platform')
    .from('nav_items')
    .select('id, app, label, route, roles, is_public, visible, sort_order')
    .order('app')
    .order('sort_order');

  return (
    <>
      <PageHeader
        title="Navigation"
        lede="Every page of every portal is a row here. Adding a page is a data change, not a deployment."
      />
      <Card title={`${(items ?? []).length} pages`}>
        <Table head={['App', 'Page', 'Route', 'Roles', 'Public', 'Shown']}>
          {(items ?? []).map((item) => (
            <tr key={item.id as string}>
              <td>{item.app as string}</td>
              <td>{item.label as string}</td>
              <td className="mono">{item.route as string}</td>
              <td>
                {(item.roles as string[]).length === 0 ? (
                  <span className="muted">Every role</span>
                ) : (
                  (item.roles as string[]).map((role) => <Badge key={role}>{label(role)}</Badge>)
                )}
              </td>
              <td>{item.is_public ? 'Yes' : 'No'}</td>
              <td>{item.visible ? 'Yes' : 'No'}</td>
            </tr>
          ))}
        </Table>
      </Card>
    </>
  );
}

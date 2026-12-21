import { requireStaffSession } from '@innovasci/auth/server';
import { Card, EmptyState, PageHeader, Table } from '@innovasci/ui';
import { formatDateTime } from '@/lib/format';

export const dynamic = 'force-dynamic';

export default async function Circulars() {
  const { client } = await requireStaffSession(['Registrar', 'AcademicDirector', 'AlumniCommsOfficer']);
  const { data: circulars } = await client
    .schema('engage')
    .from('circulars')
    .select('id, title, audience, published_at, status')
    .order('created_at', { ascending: false })
    .limit(50);

  return (
    <>
      <PageHeader title="Circulars and announcements" lede="What the Registrar and the Academic Director have published, and to whom." />
      {(circulars ?? []).length === 0 ? (
        <EmptyState title="No circular yet." />
      ) : (
        <Card title="Published circulars">
          <Table head={['Title', 'Audience', 'Status', 'Published']}>
            {(circulars ?? []).map((row) => (
              <tr key={row.id as string}>
                <td>{row.title as string}</td>
                <td>{row.audience as string}</td>
                <td>{row.status as string}</td>
                <td>{row.published_at ? formatDateTime(row.published_at as string) : '—'}</td>
              </tr>
            ))}
          </Table>
        </Card>
      )}
    </>
  );
}

import { requireStaffSession } from '@innovasci/auth/server';
import { Card, EmptyState, PageHeader, Table } from '@innovasci/ui';

export const dynamic = 'force-dynamic';

export default async function Employers() {
  const { client } = await requireStaffSession(['CareerServicesOfficer', 'AlumniCommsOfficer']);
  const { data: employers } = await client
    .schema('engage')
    .from('employers')
    .select('id, name, verified_at, status')
    .limit(50);
  const { data: opportunities } = await client
    .schema('engage')
    .from('opportunities')
    .select('id, title, status, created_at')
    .order('created_at', { ascending: false })
    .limit(50);

  return (
    <>
      <PageHeader
        title="Employers and opportunities"
        lede="An employer partner is verified before its account opens, and every posting is reviewed before it shows."
      />
      {(employers ?? []).length === 0 ? (
        <EmptyState title="No employer partner yet." />
      ) : (
        <Card title="Partners">
          <Table head={['Employer', 'Status', 'Verified']}>
            {(employers ?? []).map((row) => (
              <tr key={row.id as string}>
                <td>{row.name as string}</td>
                <td>{row.status as string}</td>
                <td>{row.verified_at ? 'Yes' : 'No'}</td>
              </tr>
            ))}
          </Table>
        </Card>
      )}
      <Card title="Postings">
        <Table head={['Opportunity', 'Status', 'Posted']}>
          {(opportunities ?? []).map((row) => (
            <tr key={row.id as string}>
              <td>{row.title as string}</td>
              <td>{row.status as string}</td>
              <td>{(row.created_at as string) ?? '—'}</td>
            </tr>
          ))}
        </Table>
      </Card>
    </>
  );
}

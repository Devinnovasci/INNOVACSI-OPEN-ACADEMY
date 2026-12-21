import { requireStaffSession } from '@innovasci/auth/server';
import { Card, EmptyState, PageHeader, Table } from '@innovasci/ui';

export const dynamic = 'force-dynamic';

export default async function Clearance() {
  const { client } = await requireStaffSession(['Registrar', 'FinanceOfficer', 'ExaminationOfficer']);
  const { data: requests } = await client
    .schema('credentials')
    .from('document_requests')
    .select('id, document_type, status, created_at, student_id')
    .order('created_at', { ascending: false })
    .limit(50);

  return (
    <>
      <PageHeader
        title="Certificate clearance"
        lede="A certificate is not issued while any clearance check fails. Each row shows why it waits."
      />
      {(requests ?? []).length === 0 ? (
        <EmptyState title="Nothing is waiting for clearance." />
      ) : (
        <Card title="Requests">
          <Table head={['Document', 'Status', 'Requested']}>
            {(requests ?? []).map((row) => (
              <tr key={row.id as string}>
                <td>{(row.document_type as string).replace(/_/g, ' ')}</td>
                <td>{row.status as string}</td>
                <td>{row.created_at as string}</td>
              </tr>
            ))}
          </Table>
        </Card>
      )}
    </>
  );
}

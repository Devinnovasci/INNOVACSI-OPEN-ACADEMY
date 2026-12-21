import { Card, EmptyState, PageHeader, Table } from '@innovasci/ui';
import { requirePortalSession } from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function Sponsor() {
  const { client } = await requirePortalSession();
  const { data: accounts } = await client.schema('admissions').from('sponsor_accounts').select('*').limit(1);
  const account = accounts?.[0];

  const { data: seats } = account
    ? await client.schema('admissions').from('sponsor_seats').select('*').limit(50)
    : { data: [] };
  const { data: nominations } = account
    ? await client.schema('admissions').from('sponsor_nominations').select('*').limit(50)
    : { data: [] };

  return (
    <>
      <PageHeader
        title="Sponsor"
        lede="Your seats, the people you nominated and their enrolment. You see only the people you nominated."
      />
      {!account ? (
        <EmptyState title="No sponsor account is linked to this sign-in." />
      ) : (
        <>
          <div className="grid">
            <div className="stat">
              <div className="label">Seats</div>
              <div className="value">{(seats ?? []).length}</div>
            </div>
            <div className="stat">
              <div className="label">Nominated people</div>
              <div className="value">{(nominations ?? []).length}</div>
            </div>
          </div>
          <Card title="Nominated people">
            <Table head={['Person', 'Status']}>
              {(nominations ?? []).map((row, index) => (
                <tr key={(row.id as string) ?? index}>
                  <td>{(row.email as string) ?? (row.name as string) ?? '—'}</td>
                  <td>{(row.status as string) ?? '—'}</td>
                </tr>
              ))}
            </Table>
          </Card>
        </>
      )}
    </>
  );
}

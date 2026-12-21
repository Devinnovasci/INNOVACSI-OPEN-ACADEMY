import { Card, EmptyState, PageHeader, Table } from '@innovasci/ui';
import { requirePortalSession } from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function Employer() {
  const { client } = await requirePortalSession();
  const { data: employers } = await client.schema('engage').from('employers').select('*').limit(1);
  const employer = employers?.[0];
  const { data: opportunities } = employer
    ? await client.schema('engage').from('opportunities').select('*').limit(50)
    : { data: [] };
  const { data: shares } = employer
    ? await client.schema('engage').from('portfolio_shares').select('*').limit(50)
    : { data: [] };

  return (
    <>
      <PageHeader
        title="Employer"
        lede="Your profile, your postings and only the portfolio items a student chose to share. An item leaves this page the moment the student revokes it."
      />
      {!employer ? (
        <EmptyState title="No employer account is linked to this sign-in." />
      ) : (
        <>
          <Card title="Opportunities">
            <Table head={['Title', 'Status']}>
              {(opportunities ?? []).map((row, index) => (
                <tr key={(row.id as string) ?? index}>
                  <td>{(row.title as string) ?? '—'}</td>
                  <td>{(row.status as string) ?? '—'}</td>
                </tr>
              ))}
            </Table>
          </Card>
          <Card title="Shared portfolios">
            <Table head={['Item', 'Shared']}>
              {(shares ?? []).map((row, index) => (
                <tr key={(row.id as string) ?? index}>
                  <td>{(row.item as string) ?? (row.kind as string) ?? '—'}</td>
                  <td>{row.revoked_at ? 'Revoked' : 'Shared'}</td>
                </tr>
              ))}
            </Table>
          </Card>
        </>
      )}
    </>
  );
}

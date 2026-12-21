import { Card, EmptyState, Notice, PageHeader, Table } from '@innovasci/ui';
import { formatDate, getDocuments, requireStudent } from '@/lib/data';
import { requestProofOfEnrolment } from '../actions';

export const dynamic = 'force-dynamic';

export default async function Documents({ searchParams }: { searchParams: { error?: string } }) {
  const { client, profile } = await requireStudent();
  const documents = await getDocuments(client, profile.user_id);

  const { data: used } = await client.schema('credentials').rpc('requests_this_month', {
    p_student: profile.user_id,
    p_type: 'proof_of_enrolment',
  });
  const { data: limit } = await client
    .schema('core')
    .from('settings')
    .select('value')
    .eq('key', 'admissions.proof_max_per_month')
    .maybeSingle();
  const allowance = Number(limit?.value ?? 0);
  const remaining = Math.max(0, allowance - Number(used ?? 0));

  return (
    <>
      <PageHeader
        title="Documents"
        lede="Certificates, statements and letters issued to you. A request shows its monthly limit before you submit."
      />
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}

      <Card title="Request a document">
        <p>
          Proof of enrolment: {remaining} of {allowance} remaining this month.
        </p>
        <form action={requestProofOfEnrolment}>
          <button type="submit" disabled={remaining === 0}>
            Request proof of enrolment
          </button>
        </form>
        {remaining === 0 ? <p className="small">The monthly limit is reached. The next request is allowed next month.</p> : null}
      </Card>

      {documents.length === 0 ? (
        <EmptyState title="No document has been issued yet." />
      ) : (
        <Card title="Issued documents">
          <Table head={['Document', 'Reference', 'Status', 'Issued']}>
            {documents.map((document) => (
              <tr key={document.id as string}>
                <td>{(document.document_type as string).replace(/_/g, ' ')}</td>
                <td className="mono">{document.reference as string}</td>
                <td>{document.status as string}</td>
                <td>{formatDate(document.issued_at as string)}</td>
              </tr>
            ))}
          </Table>
        </Card>
      )}
    </>
  );
}

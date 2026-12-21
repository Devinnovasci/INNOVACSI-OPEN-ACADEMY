import { Card, EmptyState, PageHeader, Table } from '@innovasci/ui';
import { formatDate, getDocuments, requireStudent } from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function Alumni() {
  const { client, profile } = await requireStudent();
  const documents = await getDocuments(client, profile.user_id);
  const certificates = documents.filter((row) => (row.document_type as string).includes('certificate'));

  return (
    <>
      <PageHeader
        title="Alumni"
        lede="This view appears once a certificate is issued. Your account stays the same."
      />
      {certificates.length === 0 ? (
        <EmptyState title="No certificate yet.">
          <p>When your certificate is issued, the alumni view opens here with re-download, the directory and your referral code.</p>
        </EmptyState>
      ) : (
        <Card title="Your certificates">
          <Table head={['Document', 'Reference', 'Status', 'Issued']}>
            {certificates.map((document) => (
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

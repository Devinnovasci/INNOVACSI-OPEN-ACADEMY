import { Card, Field, Notice, PageHeader, Table } from '@innovasci/ui';
import { publicClient, verify } from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function VerifyPage({ searchParams }: { searchParams: { reference?: string } }) {
  const reference = searchParams.reference?.trim();
  const result = reference ? await verify(publicClient(), reference) : null;

  return (
    <>
      <PageHeader
        title="Verify a certificate"
        lede="Enter the reference printed on the document. Nothing beyond what the document itself carries is shown."
      />
      <Card title="The reference">
        <form method="get" className="inline">
          <Field label="Certificate or statement reference" name="reference" required defaultValue={reference} />
          <button type="submit">Check</button>
        </form>
      </Card>

      {reference && !result ? (
        <Notice kind="error">
          No document carries that reference. Check the reference on the document, or contact the Registrar.
        </Notice>
      ) : null}

      {result ? (
        <Card title="The record">
          {result.valid ? (
            <Notice kind="ok">This document is valid.</Notice>
          ) : (
            <Notice kind="error">
              This document is not valid. {result.revoked_reason ?? 'It has been superseded or revoked.'}
            </Notice>
          )}
          <Table head={['Field', 'Value']}>
            <tr>
              <th scope="row">Reference</th>
              <td className="mono">{result.reference}</td>
            </tr>
            <tr>
              <th scope="row">Document</th>
              <td>{result.document_type.replace(/_/g, ' ')}</td>
            </tr>
            <tr>
              <th scope="row">Status</th>
              <td>{result.status}</td>
            </tr>
            <tr>
              <th scope="row">Holder</th>
              <td>{result.holder}</td>
            </tr>
            <tr>
              <th scope="row">Programme</th>
              <td>
                {result.programme} — {result.level}
              </td>
            </tr>
            <tr>
              <th scope="row">Issued</th>
              <td>{result.issued_on}</td>
            </tr>
            {result.superseded_by ? (
              <tr>
                <th scope="row">Superseded by</th>
                <td className="mono">{result.superseded_by}</td>
              </tr>
            ) : null}
          </Table>
        </Card>
      ) : null}
    </>
  );
}

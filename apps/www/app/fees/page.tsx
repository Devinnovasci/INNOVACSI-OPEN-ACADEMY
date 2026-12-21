import { Card, EmptyState, PageHeader, Table } from '@innovasci/ui';
import { formatDate, getFeeLines, getProfile, money, publicClient } from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function Fees() {
  const client = publicClient();
  const [lines, profile] = await Promise.all([getFeeLines(client), getProfile(client)]);

  return (
    <>
      <PageHeader
        title="Fees"
        lede="Each fee line carries its own version and effective date. An admitted student's fees stay locked to the version in force at admission."
      />
      {lines.length === 0 ? (
        <EmptyState title="The fee schedule is not published yet." />
      ) : (
        <Card title="Current fee lines">
          <Table head={['Level', 'Amount', 'Version', 'Effective from']}>
            {lines.map((line) => (
              <tr key={line.id as string}>
                <td>{line.level as string}</td>
                <td>{money(Number(line.amount), line.currency as string)}</td>
                <td className="mono">{line.version_no as number}</td>
                <td>{formatDate(line.effective_from as string, profile.time_zone)}</td>
              </tr>
            ))}
          </Table>
        </Card>
      )}
      <Card title="What the fee covers">
        <p>
          One fee per level. A repeat of a failed level carries the repeat fee. A student paying from outside Nigeria pays
          the fixed price in the currency shown at checkout, and the quote equals the charge.
        </p>
        <p>Refund bands and postponement terms are in the Regulations.</p>
      </Card>
    </>
  );
}

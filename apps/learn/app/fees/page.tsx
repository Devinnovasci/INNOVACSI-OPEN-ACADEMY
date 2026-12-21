import { Card, EmptyState, PageHeader, Table } from '@innovasci/ui';
import { formatDate, getInvoices, money, requireStudent } from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function Fees() {
  const { client, profile } = await requireStudent();
  const invoices = await getInvoices(client, profile.user_id);

  return (
    <>
      <PageHeader
        title="Fees and payments"
        lede="The quote you see at checkout is the amount charged. A payment made twice is credited or refunded."
      />
      {invoices.length === 0 ? (
        <EmptyState title="No invoice yet." />
      ) : (
        <Card title="Invoices">
          <Table head={['Invoice', 'Level', 'Amount', 'Status', 'Due', 'Paid']}>
            {invoices.map((invoice) => (
              <tr key={invoice.id as string}>
                <td className="mono">{invoice.number as string}</td>
                <td>{invoice.level as string}</td>
                <td>{money(Number(invoice.total), invoice.currency as string)}</td>
                <td>{invoice.status as string}</td>
                <td>{formatDate(invoice.due_on as string)}</td>
                <td>{invoice.paid_at ? formatDate(invoice.paid_at as string) : '—'}</td>
              </tr>
            ))}
          </Table>
        </Card>
      )}
    </>
  );
}

import { Card, EmptyState, PageHeader, Table } from '@innovasci/ui';
import { formatDate, getInbox, requireStudent } from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function Notifications() {
  const { client } = await requireStudent();
  const inbox = await getInbox(client);

  return (
    <>
      <PageHeader title="Notifications" lede="Every notice the Academy has sent you, newest first." />
      {inbox.length === 0 ? (
        <EmptyState title="Nothing yet." />
      ) : (
        <Card title="Your notices">
          <Table head={['When', 'Subject', 'Message']}>
            {inbox.map((item) => (
              <tr key={item.id as string}>
                <td>{formatDate(item.sent_at as string)}</td>
                <td>{item.subject as string}</td>
                <td>{item.body as string}</td>
              </tr>
            ))}
          </Table>
        </Card>
      )}
    </>
  );
}

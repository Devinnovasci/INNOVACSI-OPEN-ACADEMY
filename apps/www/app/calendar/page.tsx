import { Card, EmptyState, PageHeader, Table } from '@innovasci/ui';
import { formatDate, getCalendar, getProfile, publicClient } from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function CalendarPage() {
  const client = publicClient();
  const [events, profile] = await Promise.all([getCalendar(client), getProfile(client)]);

  return (
    <>
      <PageHeader
        title="Academic Calendar"
        lede="The same dates feed this page and the calendar file, so a client that subscribes sees what the Academy sees."
      />
      {events.length === 0 ? (
        <EmptyState title="No calendar entries yet." />
      ) : (
        <Card title="Entries">
          <Table head={['Date', 'Entry']}>
            {events.map((event, index) => (
              <tr key={`${event.starts_on}-${index}`}>
                <td>{formatDate(event.starts_on ?? null, profile.time_zone)}</td>
                <td>{event.title ?? event.kind}</td>
              </tr>
            ))}
          </Table>
        </Card>
      )}
    </>
  );
}

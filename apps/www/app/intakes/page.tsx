import { Card, EmptyState, PageHeader, Table } from '@innovasci/ui';
import { formatDate, getIntakes, getProfile, publicClient } from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function Intakes() {
  const client = publicClient();
  const [intakes, profile] = await Promise.all([getIntakes(client), getProfile(client)]);

  return (
    <>
      <PageHeader
        title="Intakes and Dates"
        lede="Every date is derived from the start Monday the Academic Director sets. No date is typed into this page."
      />
      {intakes.length === 0 ? (
        <EmptyState title="No intake has been set yet.">
          <p>Join the interest list from the Admission page and you are told as soon as a date is set.</p>
        </EmptyState>
      ) : (
        <Card title="Intakes">
          <Table head={['Intake', 'Starts', 'Status']}>
            {intakes.map((intake) => (
              <tr key={intake.id as string}>
                <td>
                  {intake.kind as string} {intake.year as number}
                </td>
                <td>{formatDate(intake.start_monday as string, profile.time_zone)}</td>
                <td>{intake.status as string}</td>
              </tr>
            ))}
          </Table>
        </Card>
      )}
      <Card title="The calendar">
        <p>
          The academic calendar is published as a page and as a calendar feed, both read from the same dates.
        </p>
      </Card>
    </>
  );
}

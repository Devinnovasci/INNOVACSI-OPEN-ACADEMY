import { Card, EmptyState, PageHeader, Table } from '@innovasci/ui';
import { formatDate, getProgress, requireStudent } from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function MyProgramme() {
  const { client, profile } = await requireStudent();
  const progress = await getProgress(client, profile.user_id);

  return (
    <>
      <PageHeader
        title="My programme"
        lede="Three levels. A level opens when the one before it is passed, and a failed level is repeated with the next cohort."
      />
      {progress.length === 0 ? (
        <EmptyState title="No level is active yet.">
          <p>Your first level appears here once the Registrar activates your run.</p>
        </EmptyState>
      ) : (
        <Card title="Levels">
          <Table head={['Level', 'Status', 'Result', 'Access', 'Orientation']}>
            {progress.map((row) => (
              <tr key={row.id as string}>
                <td>{row.level as string}</td>
                <td>{row.status as string}</td>
                <td>{row.result ? (row.result as string) : '—'}</td>
                <td>{row.access as string}</td>
                <td>{row.orientation_completed_at ? formatDate(row.orientation_completed_at as string) : 'Not done'}</td>
              </tr>
            ))}
          </Table>
        </Card>
      )}
    </>
  );
}

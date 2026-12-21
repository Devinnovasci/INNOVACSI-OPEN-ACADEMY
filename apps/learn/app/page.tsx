import Link from 'next/link';
import { Card, PageHeader, StatusChip } from '@innovasci/ui';
import { engagementLabel, formatDate, getInvoices, getProgress, requireStudent } from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function Dashboard() {
  const { client, profile } = await requireStudent();
  const [progress, invoices] = await Promise.all([
    getProgress(client, profile.user_id),
    getInvoices(client, profile.user_id),
  ]);

  const state = engagementLabel(progress);
  const current = progress.find((row) => row.status === 'active') ?? progress[0];
  const due = invoices.find((invoice) => invoice.status !== 'paid');

  return (
    <>
      <PageHeader
        title={`Welcome, ${profile.display_name}`}
        lede="Your week, your deadlines and what needs doing."
        actions={<StatusChip status={state === 'on track' ? 'On track' : 'Behind'} tone={state === 'on track' ? 'ok' : 'warn'} />}
      />

      <div className="grid">
        <div className="stat">
          <div className="label">Current level</div>
          <div className="value">{current ? (current.level as string) : '—'}</div>
        </div>
        <div className="stat">
          <div className="label">Weekly plan</div>
          <div className="value">10 h</div>
        </div>
        <div className="stat">
          <div className="label">Fees outstanding</div>
          <div className="value">{due ? '1 invoice' : 'None'}</div>
        </div>
        <div className="stat">
          <div className="label">Engagement</div>
          <div className="value">{state}</div>
        </div>
      </div>

      <Card title="Quick actions">
        <p className="row">
          <Link className="button" href="/fees">
            Pay fees
          </Link>
          <Link className="button secondary" href="/sessions">
            Join a live session
          </Link>
          <Link className="button quiet" href="/exam-slip">
            Download exam slip
          </Link>
        </p>
      </Card>

      <Card title="This week" actions={<Link href="/programme">My programme</Link>}>
        <p>
          Your plan is about ten hours: recorded lessons, one live session, your mentor checkpoint and your project.
          Nothing is scheduled above ten hours in any week.
        </p>
        {due ? (
          <p>
            The next payment is due {formatDate(due.due_on as string)} for invoice{' '}
            <span className="mono">{due.number as string}</span>.
          </p>
        ) : (
          <p>No payment is outstanding.</p>
        )}
      </Card>
    </>
  );
}

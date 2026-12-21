import Link from 'next/link';
import { requireStaffSession } from '@innovasci/auth/server';
import { promoteWaitlist } from '../actions';
import { Badge, Card, Field, Notice, Stat, SubmitButton } from '@/components/ui';
import { formatDate, label } from '@/lib/format';

export const dynamic = 'force-dynamic';

const OPEN = ['submitted', 'verifying', 'admitted', 'offer_sent', 'offer_accepted', 'waitlisted'];

export default async function Admissions({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { client } = await requireStaffSession(['AdmissionOfficer', 'Registrar', 'AcademicDirector', 'SuperAdmin']);

  const [queue, funnel, waitlist, runs] = await Promise.all([
    client.schema('admissions').from('v_queue').select('*').in('status', OPEN).order('submitted_at'),
    client.schema('admissions').from('v_funnel').select('*').order('leads', { ascending: false }).limit(20),
    client
      .schema('admissions')
      .from('v_queue')
      .select('id, full_name, level_run_id, submitted_at')
      .eq('status', 'waitlisted')
      .order('submitted_at'),
    client
      .schema('catalogue')
      .from('level_runs')
      .select('id, level, starts_on, run_status')
      .gte('starts_on', new Date().toISOString().slice(0, 10))
      .order('starts_on')
      .limit(50),
  ]);

  const rows = queue.data ?? [];
  const counts = {
    submitted: rows.filter((row) => row.status === 'submitted' || row.status === 'verifying').length,
    admitted: rows.filter((row) => row.status === 'admitted').length,
    accepted: rows.filter((row) => row.status === 'offer_accepted').length,
    waitlisted: rows.filter((row) => row.status === 'waitlisted').length,
  };

  const runLabels = (runs.data ?? []).map((run) => ({
    value: run.id as string,
    label: `${label(run.level as string)} · ${formatDate(run.starts_on as string)} · ${label(run.run_status as string)}`,
  }));

  return (
    <>
      <h1>Admissions</h1>
      <p className="lede">
        One queue from first enquiry to a place held. The officer verifies documents and decides; the Registrar
        settles the fee and finalises; the Academic Director signs off direct entry and chairs appeals.
      </p>

      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}

      <div className="stats">
        <Stat label="To verify or decide" value={counts.submitted} alert={counts.submitted > 0} />
        <Stat label="Offers to answer" value={counts.admitted} />
        <Stat label="Awaiting payment" value={counts.accepted} />
        <Stat label="On the waitlist" value={counts.waitlisted} />
      </div>

      <Card title="Queue">
        <table>
          <thead>
            <tr>
              <th>Applicant</th>
              <th>Country</th>
              <th>Route</th>
              <th>Status</th>
              <th>Documents</th>
              <th>Payments</th>
              <th>Admission number</th>
              <th>Submitted</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((row) => (
              <tr key={row.id as string}>
                <td>
                  <Link href={`/admissions/${row.id}`}>{row.full_name as string}</Link>
                </td>
                <td className="mono">{row.country_code as string}</td>
                <td className="small">{label(row.entry_route as string)}</td>
                <td>
                  <Badge tone={row.status === 'waitlisted' ? 'warn' : row.status === 'offer_accepted' ? 'ok' : undefined}>
                    {label(row.status as string)}
                  </Badge>
                </td>
                <td className="small">
                  {row.documents as number} ({row.documents_pending as number} pending)
                </td>
                <td className="small">{row.payments as number}</td>
                <td className="mono small">{(row.admission_number as string | null) ?? '—'}</td>
                <td className="small">{row.submitted_at ? formatDate(row.submitted_at as string) : '—'}</td>
              </tr>
            ))}
          </tbody>
        </table>
        {rows.length === 0 ? <p className="muted">Nothing in the queue.</p> : null}
      </Card>

      <Card title="Waitlist">
        <p className="muted">
          A run at its cap puts later applicants here, in the order they were decided. A place that opens goes to
          the first of them (D28).
        </p>
        <table>
          <thead>
            <tr>
              <th>Applicant</th>
              <th>Run</th>
              <th>Decided</th>
            </tr>
          </thead>
          <tbody>
            {(waitlist.data ?? []).map((row) => (
              <tr key={row.id as string}>
                <td>
                  <Link href={`/admissions/${row.id}`}>{row.full_name as string}</Link>
                </td>
                <td className="mono small">{row.level_run_id as string}</td>
                <td className="small">{row.submitted_at ? formatDate(row.submitted_at as string) : '—'}</td>
              </tr>
            ))}
          </tbody>
        </table>
        <form action={promoteWaitlist} className="inline">
          <Field label="Run with a free place" name="runId" options={runLabels} required />
          <SubmitButton>Promote the first applicant</SubmitButton>
        </form>
      </Card>

      <Card title="Funnel by source">
        <p className="muted">Every stage is counted, so a channel is judged on enrolments rather than clicks (CF10).</p>
        <table>
          <thead>
            <tr>
              <th>Campaign</th>
              <th>Partner</th>
              <th>Leads</th>
              <th>Applicants</th>
              <th>Admitted</th>
              <th>Enrolled</th>
            </tr>
          </thead>
          <tbody>
            {(funnel.data ?? []).map((row) => (
              <tr key={`${row.source_campaign}-${row.source_partner}`}>
                <td className="small">{(row.source_campaign as string | null) ?? '—'}</td>
                <td className="small">{(row.source_partner as string | null) ?? '—'}</td>
                <td className="mono">{row.leads as number}</td>
                <td className="mono">{row.applicants as number}</td>
                <td className="mono">{row.admitted as number}</td>
                <td className="mono">{row.enrolled as number}</td>
              </tr>
            ))}
          </tbody>
        </table>
        {(funnel.data ?? []).length === 0 ? <p className="muted">No lead has been recorded yet.</p> : null}
      </Card>
    </>
  );
}

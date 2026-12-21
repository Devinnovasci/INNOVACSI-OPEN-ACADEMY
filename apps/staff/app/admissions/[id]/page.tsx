import { notFound } from 'next/navigation';
import { requireStaffSession } from '@innovasci/auth/server';
import { decideApplication, finaliseAdmission, recordPayment, sendOffer, signOffDirectEntry, verifyDocument } from '../../actions';
import { Badge, Card, Field, Notice, SubmitButton } from '@/components/ui';
import { formatDate, formatDateTime, label } from '@/lib/format';

export const dynamic = 'force-dynamic';

const DECISIONS = [
  { value: 'admitted', label: 'Admit (or waitlist when the run is full)' },
  { value: 'rejected', label: 'Reject' },
];

const LEVELS = [
  { value: 'beginner', label: 'Beginner' },
  { value: 'intermediate', label: 'Intermediate' },
  { value: 'advanced', label: 'Advanced' },
];

const VERIFICATION = [
  { value: 'manual_ok', label: 'Verified by hand' },
  { value: 'auto_ok', label: 'Verified automatically' },
  { value: 'rejected', label: 'Rejected' },
];

export default async function Application({
  params,
  searchParams,
}: {
  params: { id: string };
  searchParams: { ok?: string; error?: string };
}) {
  const { client } = await requireStaffSession(['AdmissionOfficer', 'Registrar', 'AcademicDirector', 'SuperAdmin']);

  const [queue, documents, payments, offers, notes] = await Promise.all([
    client.schema('admissions').from('v_queue').select('*').eq('id', params.id).maybeSingle(),
    client.schema('admissions').from('application_documents').select('*').eq('application_id', params.id).order('uploaded_at'),
    client.schema('admissions').from('level_payments').select('*').eq('application_id', params.id).order('paid_at'),
    client.schema('admissions').from('offers').select('*').eq('application_id', params.id).order('sent_at', { ascending: false }),
    client.schema('admissions').from('decisions').select('*').eq('application_id', params.id).order('decided_at', { ascending: false }),
  ]);

  if (!queue.data) notFound();
  const application = queue.data;
  const status = application.status as string;

  return (
    <>
      <h1>{application.full_name as string}</h1>
      <p className="lede">
        {label(application.entry_route as string)} entry · {label(status)} ·{' '}
        {application.submitted_at ? `submitted ${formatDate(application.submitted_at as string)}` : 'not submitted yet'}
      </p>

      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}

      <Card title="The applicant">
        <table>
          <tbody>
            <tr>
              <th>Country</th>
              <td className="mono">{application.country_code as string}</td>
            </tr>
            <tr>
              <th>Run</th>
              <td className="mono small">{application.level_run_id as string}</td>
            </tr>
            <tr>
              <th>Admission number</th>
              <td className="mono">{(application.admission_number as string | null) ?? 'Not yet issued'}</td>
            </tr>
            <tr>
              <th>Status</th>
              <td>
                <Badge tone={status === 'enrolled' ? 'ok' : status === 'waitlisted' ? 'warn' : undefined}>
                  {label(status)}
                </Badge>
              </td>
            </tr>
          </tbody>
        </table>
      </Card>

      <Card title="Documents">
        <table>
          <thead>
            <tr>
              <th>Kind</th>
              <th>Reference</th>
              <th>State</th>
              <th>Uploaded</th>
              <th>Verify</th>
            </tr>
          </thead>
          <tbody>
            {(documents.data ?? []).map((document) => (
              <tr key={document.id as string}>
                <td className="small">{label(document.kind as string)}</td>
                <td className="mono small">{(document.reference as string | null) ?? '—'}</td>
                <td>
                  <Badge tone={document.verification_status === 'pending' ? 'warn' : document.verification_status === 'rejected' ? 'danger' : 'ok'}>
                    {label(document.verification_status as string)}
                  </Badge>
                </td>
                <td className="small">{formatDate(document.uploaded_at as string)}</td>
                <td>
                  {document.verification_status === 'pending' ? (
                    <form action={verifyDocument} className="inline">
                      <input type="hidden" name="applicationId" value={params.id} />
                      <input type="hidden" name="documentId" value={document.id as string} />
                      <Field label="Outcome" name="outcome" options={VERIFICATION} required />
                      <SubmitButton>Record</SubmitButton>
                    </form>
                  ) : (
                    <span className="small muted">{label(document.verification_status as string)}</span>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        {(documents.data ?? []).length === 0 ? <p className="muted">No document has been uploaded.</p> : null}
      </Card>

      <Card title="Decision">
        <form action={decideApplication} className="inline">
          <input type="hidden" name="applicationId" value={params.id} />
          <Field label="Decision" name="decision" options={DECISIONS} required />
          <Field label="Notes" name="notes" />
          <SubmitButton>Decide</SubmitButton>
        </form>
        <p className="muted">
          A run at its cap is never oversubscribed: admitting beyond the cap puts the applicant on the waitlist in
          the order they were decided (D28).
        </p>
        <form action={signOffDirectEntry} className="inline">
          <input type="hidden" name="applicationId" value={params.id} />
          <Field
            label="Direct-entry sign-off"
            name="decision"
            options={[
              { value: 'approved', label: 'Approved' },
              { value: 'rejected', label: 'Rejected' },
            ]}
            required
          />
          <Field label="Evidence considered" name="notes" />
          <SubmitButton>Record sign-off</SubmitButton>
        </form>
        <p className="muted">
          Direct entry is April only, Intermediate only, and needs the family&rsquo;s Programme Lead in writing
          before the officer can admit (D10).
        </p>
      </Card>

      <Card title="Offer and payment">
        <form action={sendOffer} className="inline">
          <input type="hidden" name="applicationId" value={params.id} />
          <SubmitButton>Send the offer</SubmitButton>
        </form>
        <form action={recordPayment} className="inline">
          <input type="hidden" name="applicationId" value={params.id} />
          <Field label="Level paid" name="level" options={LEVELS} required />
          <Field label="Payment reference" name="reference" required />
          <Field label="Amount" name="amount" type="number" step="0.01" />
          <SubmitButton>Record payment</SubmitButton>
        </form>
        <table>
          <thead>
            <tr>
              <th>Level</th>
              <th>Reference</th>
              <th>Amount</th>
              <th>Paid</th>
            </tr>
          </thead>
          <tbody>
            {(payments.data ?? []).map((payment) => (
              <tr key={payment.id as string}>
                <td className="small">{label(payment.level as string)}</td>
                <td className="mono small">{payment.reference as string}</td>
                <td className="mono">{(payment.amount as number | null) ?? '—'}</td>
                <td className="small">{formatDateTime(payment.paid_at as string)}</td>
              </tr>
            ))}
          </tbody>
        </table>
        {(payments.data ?? []).length === 0 ? <p className="muted">No payment recorded.</p> : null}
        <form action={finaliseAdmission} className="inline">
          <input type="hidden" name="applicationId" value={params.id} />
          <SubmitButton>Finalise the admission</SubmitButton>
        </form>
        <p className="muted">
          The admission number is issued here, once the fee is settled. Beginner is paid first, then the
          Intermediate line after the Beginner exams (D46).
        </p>
      </Card>

      <Card title="History">
        <table>
          <thead>
            <tr>
              <th>Offer</th>
              <th>Answer</th>
              <th>Sent</th>
            </tr>
          </thead>
          <tbody>
            {(offers.data ?? []).map((offer) => (
              <tr key={offer.id as string}>
                <td className="mono small">{offer.id as string}</td>
                <td className="small">{label(offer.answer as string)}</td>
                <td className="small">{formatDateTime(offer.sent_at as string)}</td>
              </tr>
            ))}
          </tbody>
        </table>
        <table>
          <thead>
            <tr>
              <th>Decision</th>
              <th>Notes</th>
              <th>Decided</th>
            </tr>
          </thead>
          <tbody>
            {(notes.data ?? []).map((decision) => (
              <tr key={decision.id as string}>
                <td className="small">{label(decision.decision as string)}</td>
                <td className="small">{(decision.notes as string | null) ?? '—'}</td>
                <td className="small">{formatDateTime(decision.decided_at as string)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </Card>
    </>
  );
}

import { Card, Notice, PageHeader, StatusChip } from '@innovasci/ui';
import { formatDate, requireStudent } from '@/lib/data';
import { acceptLegal, openRightsCase, setConsent } from './actions';

export const dynamic = 'force-dynamic';

const PURPOSES = [
  ['marketing', 'News and offers by email'],
  ['alumni_directory', 'The alumni directory'],
  ['voice_or_video', 'Voice or video in live sessions'],
  ['face_check', 'Exam face checks and screen recording'],
  ['portfolio_sharing', 'Sharing portfolio items with employers'],
  ['grade_display', 'Showing my results to my sponsor'],
  ['sponsor_result_sharing', 'Result sharing with the sponsor who nominated me'],
  ['at_risk_analytics', 'Engagement signals for early help'],
  ['employer_contact', 'Employers contacting me directly'],
  ['outcomes_report', 'Anonymised outcomes reporting'],
] as const;

const RIGHTS = [
  ['access', 'See everything you hold about me'],
  ['rectification', 'Correct something that is wrong'],
  ['erasure', 'Erase what you no longer need'],
  ['portability', 'Give me a copy I can take elsewhere'],
  ['objection', 'Stop a use I object to'],
  ['restriction', 'Restrict a use while we sort it out'],
  ['withdrawal', 'Withdraw a consent I gave'],
  ['complaint', 'Complain about how my data was handled'],
] as const;

export default async function Privacy({ searchParams }: { searchParams: { error?: string } }) {
  const { client, profile } = await requireStudent();

  const [pending, consents, documents, cases] = await Promise.all([
    client.schema('ops').rpc('pending_legal'),
    client.schema('ops').rpc('consent_state'),
    client.schema('ops').from('legal_documents').select('code, title, sort_order').order('sort_order'),
    client
      .schema('ops')
      .from('rights_cases')
      .select('id, kind, status, received_at, due_on, closed_at')
      .eq('person', profile.user_id)
      .order('received_at', { ascending: false })
      .limit(20),
  ]);

  const pendingRows = (pending.data ?? []) as { code: string; title: string; version: number }[];
  const consentRows = (consents.data ?? []) as {
    purpose: string;
    granted: boolean;
    wording_version: number | null;
    at: string | null;
  }[];
  const consentByPurpose = new Map(consentRows.map((row) => [row.purpose, row]));

  return (
    <>
      <PageHeader
        title="Privacy and your data"
        lede="Each optional use has its own choice. Withdrawing a choice applies from that moment, and a request about your data is answered within 30 days."
      />
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}

      {pendingRows.length > 0 ? (
        <Card title="Pages that need your acceptance">
          <p>
            A legal page changed, so you accept the new version before you continue. Each acceptance is kept with the
            version and the time.
          </p>
          <ul>
            {pendingRows.map((row) => (
              <li key={row.code} className="row">
                <span>
                  {row.title} · version {row.version}
                </span>
                <form action={acceptLegal}>
                  <input type="hidden" name="code" value={row.code} />
                  <button type="submit">Accept</button>
                </form>
              </li>
            ))}
          </ul>
        </Card>
      ) : (
        <Notice kind="ok">You have accepted every legal page in force.</Notice>
      )}

      <Card title="Optional uses">
        <p className="small">
          Declining any of these never fails an assessment and never costs you a mark. Exam capture never starts before
          the face-check consent is recorded.
        </p>
        <ul>
          {PURPOSES.map(([purpose, label]) => {
            const row = consentByPurpose.get(purpose);
            const granted = row?.granted === true;
            return (
              <li key={purpose} className="row">
                <span>{label}</span>
                <StatusChip status={granted ? 'Given' : 'Not given'} tone={granted ? 'ok' : 'info'} />
                {row?.at ? <span className="small">{formatDate(row.at)}</span> : null}
                <form action={setConsent}>
                  <input type="hidden" name="purpose" value={purpose} />
                  <input type="hidden" name="granted" value={granted ? 'false' : 'true'} />
                  <button type="submit" className="quiet">
                    {granted ? 'Withdraw' : 'Give consent'}
                  </button>
                </form>
              </li>
            );
          })}
        </ul>
      </Card>

      <Card title="Ask about your data">
        <form action={openRightsCase} className="stack">
          <label>
            What do you need?
            <select name="kind" required>
              {RIGHTS.map(([value, label]) => (
                <option key={value} value={value}>
                  {label}
                </option>
              ))}
            </select>
          </label>
          <label>
            Anything that helps us find it
            <textarea name="note" rows={3} />
          </label>
          <button type="submit">Open the request</button>
        </form>
      </Card>

      <Card title="Your requests">
        {(cases.data ?? []).length === 0 ? (
          <p>No request yet.</p>
        ) : (
          <ul>
            {(cases.data ?? []).map((row) => (
              <li key={row.id as string} className="row">
                <span>{String(row.kind).replace(/_/g, ' ')}</span>
                <StatusChip
                  status={String(row.status).replace(/_/g, ' ')}
                  tone={row.status === 'closed' ? 'ok' : 'info'}
                />
                <span className="small">
                  asked {formatDate(row.received_at as string)} · answer by {formatDate(row.due_on as string)}
                </span>
              </li>
            ))}
          </ul>
        )}
      </Card>

      <Card title="Legal pages">
        <ul>
          {(documents.data ?? []).map((row) => (
            <li key={row.code as string}>
              {row.title as string}
            </li>
          ))}
        </ul>
      </Card>
    </>
  );
}

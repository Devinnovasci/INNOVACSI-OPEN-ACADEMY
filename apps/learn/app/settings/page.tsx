import Link from 'next/link';
import { Card, Notice, PageHeader, StatusChip } from '@innovasci/ui';
import { formatDate, requireStudent } from '@/lib/data';
import { setConsent } from '../privacy/actions';

export const dynamic = 'force-dynamic';

const PURPOSES = [
  ['marketing', 'News and marketing messages'],
  ['alumni_directory', 'The alumni directory'],
  ['voice_or_video', 'Voice or video in live sessions'],
  ['face_check', 'Exam face check and recording'],
  ['portfolio_sharing', 'Sharing portfolio items with employers'],
  ['at_risk_analytics', 'At-risk analytics for my mentor'],
] as const;

export default async function Settings({ searchParams }: { searchParams: { error?: string } }) {
  const { client } = await requireStudent();
  const { data } = await client.schema('ops').rpc('consent_state');
  const consents = (data ?? []) as { purpose: string; granted: boolean; at: string | null }[];
  const byPurpose = new Map(consents.map((row) => [row.purpose, row]));

  return (
    <>
      <PageHeader
        title="Profile and settings"
        lede="Each optional use of your data has its own choice. Withdrawing a choice applies from that moment."
      />
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}

      <Card title="Consent choices">
        <ul>
          {PURPOSES.map(([purpose, label]) => {
            const row = byPurpose.get(purpose);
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

      <p className="small">
        <Link href="/privacy">Privacy and your data</Link> holds the legal pages you must accept and every request about
        your records.
      </p>

      <Card title="Security">
        <p>
          Your account needs a second step before it opens. Manage your authenticator, recovery codes and active devices
          here; a lost factor is reset only after an identity check and a second approver.
        </p>
      </Card>
    </>
  );
}

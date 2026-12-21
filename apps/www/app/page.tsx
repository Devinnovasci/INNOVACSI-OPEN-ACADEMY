import Link from 'next/link';
import { Card, PageHeader, StatusChip } from '@innovasci/ui';
import {
  chipTone,
  formatDate,
  getFamilies,
  getIntakes,
  getProfile,
  getStatusChip,
  publicClient,
} from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function Home() {
  const client = publicClient();
  const [profile, families, intakes] = await Promise.all([
    getProfile(client),
    getFamilies(client),
    getIntakes(client),
  ]);

  const nextIntake = intakes.find((intake) => intake.status !== 'closed') ?? intakes[0];
  const chips = nextIntake
    ? await Promise.all(
        families.slice(0, 6).map(async (family) => ({
          family,
          status: await getStatusChip(client, family.id as string, nextIntake.id as string),
        })),
      )
    : [];

  return (
    <>
      <PageHeader
        title={profile.name}
        lede={profile.tagline}
        actions={
          <Link className="button" href="https://apply.innovasciopenacademy.com.ng">
            Start an application
          </Link>
        }
      />

      <div className="grid">
        <div className="stat">
          <div className="label">Programme families</div>
          <div className="value">{families.length}</div>
        </div>
        <div className="stat">
          <div className="label">Levels for each family</div>
          <div className="value">3</div>
        </div>
        <div className="stat">
          <div className="label">Weekly effort</div>
          <div className="value">10 h</div>
        </div>
        <div className="stat">
          <div className="label">Language</div>
          <div className="value">{profile.language_of_instruction}</div>
        </div>
      </div>

      <Card title="The next intake">
        {nextIntake ? (
          <p>
            {nextIntake.kind === 'January' ? 'January' : 'April'} {nextIntake.year}, starting{' '}
            {formatDate(nextIntake.start_monday, profile.time_zone)}.{' '}
            <Link href="/intakes">All intakes and dates</Link>.
          </p>
        ) : (
          <p>No intake has been set yet. The Academic Director sets each intake as data, and it appears here at once.</p>
        )}
      </Card>

      <Card title="Where the families stand" actions={<Link href="/programmes">All programmes</Link>}>
        <ul>
          {chips.map(({ family, status }) => (
            <li key={family.id as string} className="row">
              <Link href={`/programmes/${family.id}`}>{family.name}</Link>
              <StatusChip status={status} tone={chipTone(status)} />
            </li>
          ))}
        </ul>
      </Card>

      <Card title="How the Academy works">
        <p>
          Three Domains, thirty-three programme families, three levels each. A level is about ten hours a week, never
          more than ten in any week. Lessons are recorded with captions and a transcript, and every required reading is
          open access.
        </p>
        <p>
          <Link href="/admission">Admission</Link> · <Link href="/fees">Fees</Link> ·{' '}
          <Link href="/regulations">Regulations</Link> · <Link href="/support">Support</Link>
        </p>
      </Card>
    </>
  );
}

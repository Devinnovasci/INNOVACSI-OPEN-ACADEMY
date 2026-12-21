import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Card, PageHeader, StatusChip } from '@innovasci/ui';
import { chipTone, getFamily, getIntakes, getLevels, getProfile, getStatusChip, publicClient } from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function FamilyPage({ params }: { params: { family: string } }) {
  const client = publicClient();
  const [family, levels, intakes, profile] = await Promise.all([
    getFamily(client, params.family),
    getLevels(client, params.family),
    getIntakes(client),
    getProfile(client),
  ]);
  if (!family) notFound();

  const intake = intakes.find((row) => row.status !== 'closed') ?? intakes[0];
  const status = intake ? await getStatusChip(client, family.id as string, intake.id as string) : 'Open';

  return (
    <>
      <PageHeader
        title={family.name as string}
        lede={`${profile.language_of_instruction} is the language of instruction. About ten hours a week, never more than ten in any week.`}
        actions={<StatusChip status={status} tone={chipTone(status)} />}
      />

      <Card title="The three levels">
        <ul>
          {levels.map((programme) => (
            <li key={programme.id as string}>
              <strong>{programme.name}</strong> — {programme.duration_months} months
              <ul>
                {(programme.levels ?? []).map((level: { id: string; level: string; published_at: string | null }) => (
                  <li key={level.id}>
                    {level.level}
                    {level.published_at ? '' : ' (not yet published)'}
                  </li>
                ))}
              </ul>
            </li>
          ))}
        </ul>
      </Card>

      <Card title="Terms">
        <p>
          Refund bands, postponement terms and consolidation terms come from the Regulations and the fee schedule.{' '}
          <Link href="/regulations">Read the Regulations</Link>.
        </p>
        <p>
          If a run is postponed you may defer, transfer or take a full refund. If a new Beginner run is consolidated you
          are told the reason, shown the receiving family and the relationship note, and given three equal choices.
        </p>
      </Card>
    </>
  );
}

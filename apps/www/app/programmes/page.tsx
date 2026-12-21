import Link from 'next/link';
import { Card, EmptyState, PageHeader, StatusChip } from '@innovasci/ui';
import { chipTone, getDomains, getFamilies, getIntakes, getStatusChip, publicClient } from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function Programmes() {
  const client = publicClient();
  const [domains, families, intakes] = await Promise.all([
    getDomains(client),
    getFamilies(client),
    getIntakes(client),
  ]);
  const intake = intakes.find((row) => row.status !== 'closed') ?? intakes[0];

  const chips = new Map<string, string>();
  if (intake) {
    for (const family of families) {
      chips.set(family.id as string, await getStatusChip(client, family.id as string, intake.id as string));
    }
  }

  return (
    <>
      <PageHeader
        title="Programmes"
        lede="Every family is grouped by Domain, then by family and level. Each status chip is read from the run records."
      />
      {domains.length === 0 ? (
        <EmptyState title="The catalogue is not published yet.">
          <p>Programme families appear here as soon as the Registrar publishes them.</p>
        </EmptyState>
      ) : (
        domains.map((domain) => {
          const inDomain = families.filter((family) => family.domain_id === domain.id);
          return (
            <Card key={domain.id as string} title={domain.name as string}>
              {inDomain.length === 0 ? (
                <p className="muted">No family is published in this Domain yet.</p>
              ) : (
                <ul>
                  {inDomain.map((family) => {
                    const status = chips.get(family.id as string) ?? 'Open';
                    return (
                      <li key={family.id as string} className="row">
                        <Link href={`/programmes/${family.id}`}>{family.name}</Link>
                        <StatusChip status={status} tone={chipTone(status)} />
                      </li>
                    );
                  })}
                </ul>
              )}
            </Card>
          );
        })
      )}
    </>
  );
}

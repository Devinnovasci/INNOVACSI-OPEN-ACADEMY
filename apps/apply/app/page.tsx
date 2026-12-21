import Link from 'next/link';
import { Card, PageHeader, Steps } from '@innovasci/ui';
import { getFamilies, getIntakes, publicClient } from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function Start() {
  const client = publicClient();
  const [families, intakes] = await Promise.all([getFamilies(client), getIntakes(client)]);
  const intake = intakes.find((row) => row.status !== 'closed') ?? intakes[0];

  return (
    <>
      <PageHeader
        title="Apply"
        lede="Seven steps, each with a date. The readiness check never blocks you."
      />
      <Steps current={1} steps={['Readiness', 'Application', 'Documents', 'Scholarship', 'Submit', 'Offer', 'Payment']} />

      <Card title="Before you start">
        <p>
          {families.length} programme families are open. {intake ? `The next intake starts in ${intake.year}.` : 'No intake date is set yet.'}
        </p>
        <p className="row">
          <Link className="button" href="/readiness">
            Take the readiness check
          </Link>
          <Link className="button quiet" href="/status">
            Check my status
          </Link>
        </p>
      </Card>

      <Card title="What you need">
        <ul>
          <li>A computer you already have. No software to buy.</li>
          <li>About ten hours a week for a level, never more than ten in any week.</li>
          <li>Documents for verification: your identity document and your highest qualification.</li>
        </ul>
      </Card>
    </>
  );
}

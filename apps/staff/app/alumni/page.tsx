import { requireStaffSession } from '@innovasci/auth/server';
import { Card, PageHeader, Stat } from '@innovasci/ui';

export const dynamic = 'force-dynamic';

export default async function AlumniOversight() {
  const { client } = await requireStaffSession(['AlumniCommsOfficer', 'CareerServicesOfficer', 'FinanceOfficer']);
  const [alumni, chapters, gifts, mentorships] = await Promise.all([
    client.schema('engage').from('alumni').select('id', { count: 'exact', head: true }),
    client.schema('engage').from('chapters').select('id', { count: 'exact', head: true }),
    client.schema('engage').from('gifts').select('id', { count: 'exact', head: true }),
    client.schema('engage').from('mentorships').select('id', { count: 'exact', head: true }),
  ]);

  return (
    <>
      <PageHeader
        title="Alumni, chapters and giving"
        lede="The alumni directory respects each opt-in. A gift is separate from a fee and enters the scholarship funding source."
      />
      <div className="grid">
        <Stat label="Alumni" value={alumni.count ?? 0} />
        <Stat label="Chapters" value={chapters.count ?? 0} />
        <Stat label="Gifts" value={gifts.count ?? 0} />
        <Stat label="Mentorships" value={mentorships.count ?? 0} />
      </div>
      <Card title="What this page does not show">
        <p>
          Contact details of an alumnus who has not opted in. A donor sees results only with each student's consent.
        </p>
      </Card>
    </>
  );
}

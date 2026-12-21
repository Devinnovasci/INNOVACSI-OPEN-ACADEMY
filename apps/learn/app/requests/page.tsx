import { Card, Field, Notice, PageHeader } from '@innovasci/ui';
import { getProgress, requireStudent } from '@/lib/data';
import { requestLeave } from '../actions';

export const dynamic = 'force-dynamic';

export default async function Requests({ searchParams }: { searchParams: { error?: string; ok?: string } }) {
  const { client, profile } = await requireStudent();
  const progress = await getProgress(client, profile.user_id);
  const runId = (progress[0]?.level_run_id as string | undefined) ?? '';

  return (
    <>
      <PageHeader
        title="Requests and reports"
        lede="Extenuating circumstances, leave, change of family, deferment, withdrawal, remarking, appeals, complaints and data rights each show their deadline before you submit."
      />
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}
      {searchParams.ok ? <Notice kind="ok">Your request has been recorded.</Notice> : null}

      <Card title="Request leave">
        <form action={requestLeave}>
          <input type="hidden" name="student" value={profile.user_id} />
          <input type="hidden" name="run" value={runId} />
          <Field label="Reason" name="reason" type="textarea" required hint="Leave is granted within its limit and leaves a dated record." />
          <Field label="Evidence reference" name="evidence" hint="Optional. Name the file you uploaded." />
          <button type="submit">Submit the request</button>
        </form>
      </Card>

      <Card title="Other requests">
        <p>
          Extenuating circumstances produce a make-up on a new exam instance with no penalty. A change of family is
          decided before the run starts. A withdrawal and refund follows the refund bands.
        </p>
        <p className="small">Each of these is opened from the page named in the Regulations, with its own deadline.</p>
      </Card>
    </>
  );
}

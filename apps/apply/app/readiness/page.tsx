import { Card, Field, Notice, PageHeader, Steps } from '@innovasci/ui';
import { joinInterestList, publicClient, recordReadiness } from '@/lib/data';

export const dynamic = 'force-dynamic';

async function submit(formData: FormData) {
  'use server';
  const failure = await recordReadiness(publicClient(), {
    lead: String(formData.get('lead') || '') || null,
    browser: String(formData.get('browser') ?? 'unknown'),
    os: String(formData.get('os') ?? 'unknown'),
    memoryMb: Number(formData.get('memory') ?? 0),
    mbps: Number(formData.get('mbps') ?? 0),
    screen: String(formData.get('screen') ?? 'unknown'),
    camera: formData.get('camera') === 'on',
    microphone: formData.get('microphone') === 'on',
  });
  if (failure) throw new Error(failure);
}

export default function Readiness({ searchParams }: { searchParams: { joined?: string } }) {
  return (
    <>
      <PageHeader
        title="Readiness check"
        lede="A short check of your connection, your computer and your study time. It never blocks an application."
      />
      <Steps current={1} steps={['Readiness', 'Application', 'Documents', 'Scholarship', 'Submit', 'Offer', 'Payment']} />
      {searchParams.joined ? <Notice kind="ok">You are on the interest list. You are told as soon as a date is set.</Notice> : null}

      <Card title="Tell us what you are using">
        <form action={submit}>
          <Field label="Browser" name="browser" required defaultValue="Chrome" />
          <Field label="Operating system" name="os" required defaultValue="Android" />
          <Field label="Memory in megabytes" name="memory" type="number" min="512" defaultValue={2048} required />
          <Field label="Connection speed in Mbps" name="mbps" type="number" step="0.1" min="0.1" defaultValue={3} required />
          <Field label="Screen size" name="screen" defaultValue="360x800" required />
          <label className="check">
            <input type="checkbox" name="camera" /> I have a camera
          </label>
          <label className="check">
            <input type="checkbox" name="microphone" /> I have a microphone
          </label>
          <button type="submit">Record the check</button>
        </form>
      </Card>

      <Card title="Join the interest list">
        <form action={joinInterest}>
          <Field label="Email address or phone number" name="contact" required />
          <button type="submit" className="quiet">
            Join the interest list
          </button>
        </form>
      </Card>
    </>
  );
}

async function joinInterest(formData: FormData) {
  'use server';
  const failure = await joinInterestList(publicClient(), String(formData.get('contact')), 'waiting_for_date', null);
  if (failure) throw new Error(failure);
}

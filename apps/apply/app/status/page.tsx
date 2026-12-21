import { Card, Field, PageHeader } from '@innovasci/ui';

export const dynamic = 'force-dynamic';

export default function Status() {
  return (
    <>
      <PageHeader title="Application status" lede="Each step and its date, read from your application record." />
      <Card title="Find your application">
        <form method="get" className="inline">
          <Field label="Application reference" name="reference" required hint="The reference in your acknowledgement message." />
          <button type="submit">Show my status</button>
        </form>
      </Card>
      <Card title="What the steps mean">
        <p>
          Readiness, application, documents, scholarship pre-check, submission, offer and payment. The offer window and
          the decision lead time come from the settings, never from a page.
        </p>
      </Card>
    </>
  );
}

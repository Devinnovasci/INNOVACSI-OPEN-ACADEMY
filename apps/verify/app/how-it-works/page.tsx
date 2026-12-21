import { Card, PageHeader } from '@innovasci/ui';

export default function HowItWorks() {
  return (
    <>
      <PageHeader
        title="How verification works"
        lede="Every certificate carries a digital signature and a reference that resolves to one record."
      />
      <Card title="What is checked">
        <p>
          The reference resolves to the document record. The page shows the holder name as printed, the programme, the
          level, the result, the issue date and whether the document is valid, superseded or revoked.
        </p>
      </Card>
      <Card title="What is never shown">
        <p>
          Contact details, individual assessment marks and any personal data beyond what the document carries. A
          reissue keeps the original record and marks the earlier document superseded.
        </p>
      </Card>
    </>
  );
}

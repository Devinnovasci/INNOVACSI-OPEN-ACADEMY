import { Card, PageHeader } from '@innovasci/ui';

export default function NoAccess() {
  return (
    <>
      <PageHeader title="No access" lede="This account cannot open the Student Portal." />
      <Card title="What to do">
        <p>
          If you believe this is wrong, open a ticket with Support. An account that is not active, or that is not a
          student or alumni account, cannot reach student data.
        </p>
      </Card>
    </>
  );
}

import Link from 'next/link';
import { Card, PageHeader } from '@innovasci/ui';
import { getLegalDocuments, publicClient } from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function Legal() {
  const client = publicClient();
  const documents = await getLegalDocuments(client);

  return (
    <>
      <PageHeader
        title="Legal pages"
        lede="Each page is versioned. When a page changes, you accept the new version before you continue."
      />
      <Card title="In force">
        <ul>
          {documents.map((document) => (
            <li key={document.code}>
              <Link href={`/legal/${document.code}`}>{document.title}</Link>
              {document.version ? <span className="small"> · version {document.version}</span> : null}
            </li>
          ))}
        </ul>
      </Card>
      <p className="small">
        <Link href="/">Home</Link> · <Link href="/programmes">Programmes</Link> · <Link href="/support">Support</Link>
      </p>
    </>
  );
}

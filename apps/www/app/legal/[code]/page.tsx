import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Card, PageHeader } from '@innovasci/ui';
import { getLegalDocument, publicClient } from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function LegalPage({ params }: { params: { code: string } }) {
  const document = await getLegalDocument(publicClient(), params.code);
  if (!document) notFound();

  return (
    <>
      <PageHeader title={document.title} lede={`Version ${document.version} · published ${document.published_on}`} />
      <Card title="The page">
        <div className="prose">
          {document.body.map((block, index) => {
            if (block.startsWith('## ')) return <h3 key={index}>{block.slice(3)}</h3>;
            if (block.startsWith('# ')) return <h2 key={index}>{block.slice(2)}</h2>;
            return <p key={index}>{block}</p>;
          })}
        </div>
      </Card>
      <p className="small">
        <Link href="/legal">All legal pages</Link> · <Link href="/">Home</Link>
      </p>
    </>
  );
}

import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Card, PageHeader } from '@innovasci/ui';
import { getPage, publicClient } from '@/lib/data';

export const dynamic = 'force-dynamic';

export default async function ContentPage({ params }: { params: { slug: string } }) {
  const page = await getPage(publicClient(), params.slug);
  if (!page) notFound();

  return (
    <>
      <PageHeader title={page.title} lede={page.summary} />
      {page.body.map((block) => (
        <Card key={block.heading} title={block.heading}>
          {block.paragraphs.map((paragraph) => (
            <p key={paragraph.slice(0, 40)}>{paragraph}</p>
          ))}
        </Card>
      ))}
      <p className="small">
        <Link href="/programmes">Programmes</Link> · <Link href="/fees">Fees</Link> ·{' '}
        <Link href="/admission">Admission</Link> · <Link href="/support">Support</Link>
      </p>
    </>
  );
}

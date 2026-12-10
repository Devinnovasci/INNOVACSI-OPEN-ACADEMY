import type { Metadata } from 'next';
import { PublicPage } from '@/components/public/PublicPage';

export const dynamic = 'force-dynamic';

export const metadata: Metadata = {
  title: 'Programmes',
  description:
    '33 programme families across three domains, each with beginner, intermediate and advanced levels. Every level runs for 13 weeks in a cohort.',
  alternates: { canonical: '/programmes' },
};

export default function Page() {
  return (
    <PublicPage
      slug="programmes"
      title="Programmes"
      lead="33 programme families across three domains, each with beginner, intermediate and advanced levels. Every level runs for 13 weeks in a cohort."
      defaultKeys={['catalogue']}
    />
  );
}

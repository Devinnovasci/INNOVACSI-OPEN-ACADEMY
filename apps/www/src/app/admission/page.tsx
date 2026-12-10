import type { Metadata } from 'next';
import { PublicPage } from '@/components/public/PublicPage';

export const dynamic = 'force-dynamic';

export const metadata: Metadata = {
  title: 'Admission',
  description: 'Who may apply, the documents to provide and the dates for the next intake.',
  alternates: { canonical: '/admission' },
};

export default function Page() {
  return (
    <PublicPage
      slug="admission"
      title="Admission"
      lead="Who may apply, the documents to provide and the dates for the next intake."
      defaultKeys={['entry_requirements', 'dates']}
    />
  );
}

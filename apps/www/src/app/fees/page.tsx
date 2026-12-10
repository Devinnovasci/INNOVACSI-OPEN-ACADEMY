import type { Metadata } from 'next';
import { PublicPage } from '@/components/public/PublicPage';

export const dynamic = 'force-dynamic';

export const metadata: Metadata = {
  title: 'Fees',
  description:
    'The current fee for each level, in Naira and US Dollars. Fees are versioned and the amount charged always matches the amount quoted.',
  alternates: { canonical: '/fees' },
};

export default function Page() {
  return (
    <PublicPage
      slug="fees"
      title="Fees"
      lead="The current fee for each level, in Naira and US Dollars. Fees are versioned and the amount charged always matches the amount quoted."
      defaultKeys={['fees']}
    />
  );
}

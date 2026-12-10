import type { Metadata } from 'next';
import { PublicPage } from '@/components/public/PublicPage';

export const dynamic = 'force-dynamic';

export const metadata: Metadata = {
  title: 'Terms of Service',
  description:
    'The terms that apply when you use the Academy, create an account or accept an offer.',
  alternates: { canonical: '/terms' },
};

export default function Page() {
  return (
    <PublicPage
      slug="terms"
      title="Terms of Service"
      lead="The terms that apply when you use the Academy, create an account or accept an offer."
      defaultKeys={['legal']}
    />
  );
}

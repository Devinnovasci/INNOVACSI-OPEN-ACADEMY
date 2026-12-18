import type { Metadata } from 'next';
import { PublicPage } from '@/components/public/PublicPage';

export const dynamic = 'force-dynamic';

export const metadata: Metadata = {
  title: 'Privacy Policy',
  description:
    'How the Academy collects, uses and protects personal data, and how to exercise your rights.',
  alternates: { canonical: '/privacy' },
};

export default function Page() {
  return (
    <PublicPage
      slug="privacy"
      title="Privacy Policy"
      lead="How the Academy collects, uses and protects personal data, and how to exercise your rights."
      defaultKeys={['legal']}
    />
  );
}

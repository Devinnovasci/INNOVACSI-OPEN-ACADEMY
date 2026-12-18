import type { Metadata } from 'next';
import { PublicPage } from '@/components/public/PublicPage';

export const dynamic = 'force-dynamic';

export const metadata: Metadata = {
  title: 'Cookie Policy',
  description:
    'The cookies and similar technologies used on Academy sites, and the choices available to you.',
  alternates: { canonical: '/cookies' },
};

export default function Page() {
  return (
    <PublicPage
      slug="cookies"
      title="Cookie Policy"
      lead="The cookies and similar technologies used on Academy sites, and the choices available to you."
      defaultKeys={['legal']}
    />
  );
}

import type { Metadata } from 'next';
import { PublicPage } from '@/components/public/PublicPage';

export const dynamic = 'force-dynamic';

export const metadata: Metadata = {
  title: 'Contact',
  description: 'Speak to the Academy about an application, a programme or a document.',
  alternates: { canonical: '/contact' },
};

export default function Page() {
  return (
    <PublicPage
      slug="contact"
      title="Contact"
      lead="Speak to the Academy about an application, a programme or a document."
      defaultKeys={['contact']}
    />
  );
}

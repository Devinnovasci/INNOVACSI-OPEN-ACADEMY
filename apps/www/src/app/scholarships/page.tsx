import type { Metadata } from 'next';
import { PublicPage } from '@/components/public/PublicPage';

export const dynamic = 'force-dynamic';

export const metadata: Metadata = {
  title: 'Scholarships',
  description:
    'Need-based and merit awards. Each entry shows who may apply and when the window opens and closes.',
  alternates: { canonical: '/scholarships' },
};

export default function Page() {
  return (
    <PublicPage
      slug="scholarships"
      title="Scholarships"
      lead="Need-based and merit awards. Each entry shows who may apply and when the window opens and closes."
      defaultKeys={['scholarships']}
    />
  );
}

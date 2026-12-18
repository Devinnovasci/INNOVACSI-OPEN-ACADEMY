import type { Metadata } from 'next';
import { PublicPage } from '@/components/public/PublicPage';

export const dynamic = 'force-dynamic';

export const metadata: Metadata = {
  title: 'Intakes and dates',
  description:
    'Application windows, teaching start dates and the published live-session timetable.',
  alternates: { canonical: '/intakes' },
};

export default function Page() {
  return (
    <PublicPage
      slug="intakes"
      title="Intakes and dates"
      lead="Application windows, teaching start dates and the published live-session timetable."
      defaultKeys={['dates', 'timetable']}
    />
  );
}

import '@innovasci/ui/styles.css';
import type { Metadata } from 'next';
import { AppShell } from '@innovasci/ui';
import { getNav, getTagline, publicClient } from '@/lib/data';

export const dynamic = 'force-dynamic';

export const metadata: Metadata = {
  title: 'Verify a certificate — InnovaSci Open Academy',
  description: 'Check a certificate or statement issued by InnovaSci Open Academy.',
};

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  const client = publicClient();
  const [nav, tagline] = await Promise.all([getNav(client), getTagline(client)]);

  return (
    <html lang="en-GB">
      <body>
        <AppShell app="Verify" tagline={tagline} nav={nav}>
          {children}
        </AppShell>
      </body>
    </html>
  );
}

import '@innovasci/ui/styles.css';
import type { Metadata } from 'next';
import { AppShell } from '@innovasci/ui';
import { getNav, getProfile, publicClient } from '@/lib/data';

export const dynamic = 'force-dynamic';

export async function generateMetadata(): Promise<Metadata> {
  const profile = await getProfile(publicClient());
  return { title: `${profile.name} — ${profile.tagline}`, description: profile.tagline };
}

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  const client = publicClient();
  const [profile, nav] = await Promise.all([getProfile(client), getNav(client)]);

  return (
    <html lang="en-GB">
      <body>
        <AppShell
          app="Public site"
          tagline={profile.tagline}
          nav={nav.map((item) => ({ label: item.label, route: item.route }))}
        >
          {children}
        </AppShell>
      </body>
    </html>
  );
}

import '@innovasci/ui/styles.css';
import type { Metadata } from 'next';
import { AppShell } from '@innovasci/ui';
import { createServerSupabase, getCurrentUser } from '@innovasci/auth/server';
import { getNav, getTagline } from '@/lib/data';
import { signOut } from './actions';

export const dynamic = 'force-dynamic';

export const metadata: Metadata = {
  title: 'Student Portal — InnovaSci Open Academy',
  description: 'Your programme, your work, your results.',
};

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  const client = createServerSupabase();
  const [user, nav, tagline] = await Promise.all([getCurrentUser(client), getNav(client), getTagline(client)]);

  return (
    <html lang="en-GB">
      <body>
        <AppShell
          app="Student Portal"
          tagline={tagline}
          nav={nav}
          actingAs={
            user ? (
              <form action={signOut} className="who">
                <span>{user.email}</span>
                <button type="submit" className="quiet">
                  Sign out
                </button>
              </form>
            ) : null
          }
        >
          {children}
        </AppShell>
      </body>
    </html>
  );
}

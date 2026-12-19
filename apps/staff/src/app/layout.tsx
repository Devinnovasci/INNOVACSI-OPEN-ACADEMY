import type { Metadata, Viewport } from 'next';
import './styles/globals.css';
import { NoticeStrip } from '@innovasci/ui';
import { getSiteUrl } from '@innovasci/config';

const basePath = '/staff';

export const metadata: Metadata = {
  metadataBase: new URL(getSiteUrl()),
  title: {
    default: 'InnovaSci Open Academy',
    template: '%s | InnovaSci Open Academy',
  },
  description:
    'Professional career programmes in computational sciences. Learn without limits. Lead without fear.',
  keywords: [
    'computational sciences',
    'professional programmes',
    'online learning',
    'career development',
    'Nigeria',
  ],
  authors: [{ name: 'InnovaSci Open Academy' }],
  creator: 'InnovaSci Open Academy',
  publisher: 'InnovaSci Open Academy',
  robots: 'index, follow',
  openGraph: {
    type: 'website',
    locale: 'en_NG',
    url: basePath || '/',
    siteName: 'InnovaSci Open Academy',
    title: 'InnovaSci Open Academy',
    description: 'Professional career programmes in computational sciences.',
    images: [
      {
        url: `${basePath}/og-image.png`,
        width: 1200,
        height: 630,
        alt: 'InnovaSci Open Academy',
      },
    ],
  },
  twitter: {
    card: 'summary_large_image',
    title: 'InnovaSci Open Academy',
    description: 'Professional career programmes in computational sciences.',
    images: [`${basePath}/og-image.png`],
  },
  verification: {
    google: 'google-site-verification-code',
  },
};

export const viewport: Viewport = {
  themeColor: '#102A72',
  width: 'device-width',
  initialScale: 1,
  maximumScale: 5,
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <head>
        <link rel="icon" href={`${basePath}/favicon.ico`} sizes="any" />
        <link rel="icon" href={`${basePath}/icon-blue-32.png`} sizes="32x32" type="image/png" />
        <link rel="icon" href={`${basePath}/icon-blue-192.png`} sizes="192x192" type="image/png" />
        <link rel="apple-touch-icon" href={`${basePath}/icon-blue-180.png`} />
        <link rel="manifest" href={`${basePath}/manifest.json`} />
      </head>
      <body className="antialiased min-h-screen bg-white text-dark-navy">
        <header>
          <a href="#main-content" className="skip-link">
            Skip to main content
          </a>
          <nav
            aria-label="Staff"
            style={{
              display: 'flex',
              gap: 16,
              padding: '12px 24px',
              borderBottom: '1px solid var(--colour-primary)',
            }}
          >
            <a href={`${basePath}/notices`}>Notices</a>
            <a href={`${basePath}/team`}>Team</a>
            <a href={`${basePath}/admissions`}>Admissions</a>
            <a href={`${basePath}/finance`}>Finance</a>
          </nav>
        </header>
        <NoticeStrip portal="staff" component="staff_portal" />
        <main id="main-content">{children}</main>
      </body>
    </html>
  );
}

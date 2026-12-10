import type { Metadata, Viewport } from 'next';
import './styles/globals.css';
import { NoticeStrip } from '@innovasci/ui';
import { getSiteUrl } from '@innovasci/config';
import { SiteFooter, SiteHeader } from '@/components/SiteChrome';

const basePath = '';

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
        <a href="#main-content" className="skip-link">
          Skip to main content
        </a>
        <NoticeStrip portal="www" component="public_site" />
        <SiteHeader />
        {children}
        <SiteFooter />
      </body>
    </html>
  );
}

import Link from 'next/link';
import type { CSSProperties, ReactNode } from 'react';
import { Container, Grid, PoweredBy, Seal, Stack, Tagline } from '@innovasci/ui';

const NAV_LINKS = [
  { href: '/programmes', label: 'Programmes' },
  { href: '/fees', label: 'Fees' },
  { href: '/intakes', label: 'Intakes' },
  { href: '/scholarships', label: 'Scholarships' },
  { href: '/admission', label: 'Admission' },
  { href: '/contact', label: 'Contact' },
];

const FOOTER_LINKS = {
  Programmes: [
    { href: '/programmes', label: 'All programmes' },
    { href: '/intakes', label: 'Intakes and dates' },
    { href: '/fees', label: 'Fees' },
    { href: '/scholarships', label: 'Scholarships' },
  ],
  Support: [
    { href: '/admission', label: 'Admission help' },
    { href: '/verify', label: 'Verify a certificate' },
    { href: '/contact', label: 'Contact us' },
  ],
  Legal: [
    { href: '/terms', label: 'Terms of Service' },
    { href: '/privacy', label: 'Privacy Policy' },
    { href: '/cookies', label: 'Cookie Policy' },
  ],
};

const linkStyle = {
  color: 'rgba(255,255,255,0.72)',
  fontSize: '0.875rem',
  textDecoration: 'none',
};

export function SiteHeader() {
  return (
    <header
      style={{
        backgroundColor: 'var(--colour-white, #FFFFFF)',
        borderBottom: '1px solid rgba(16, 42, 114, 0.1)',
      }}
    >
      <Container size="xl">
        <nav
          aria-label="Main"
          style={{
            display: 'flex',
            flexWrap: 'wrap',
            alignItems: 'center',
            justifyContent: 'space-between',
            gap: '1rem',
            padding: '0.75rem 0',
          }}
        >
          <Link
            href="/"
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: '0.75rem',
              color: 'var(--colour-dark-navy, #102A72)',
              textDecoration: 'none',
              fontWeight: 700,
            }}
          >
            <Seal size="sm" variant="colour" />
            <span>InnovaSci Open Academy</span>
          </Link>

          <div
            style={{
              display: 'flex',
              flexWrap: 'wrap',
              alignItems: 'center',
              gap: '1rem',
            }}
          >
            {NAV_LINKS.map(item => (
              <Link
                key={item.href}
                href={item.href}
                style={{
                  color: 'var(--colour-dark-navy, #102A72)',
                  fontSize: '0.9375rem',
                  textDecoration: 'none',
                }}
              >
                {item.label}
              </Link>
            ))}
            <Link
              href="/apply"
              style={{
                backgroundColor: 'var(--colour-deep-blue, #035DF7)',
                color: '#FFFFFF',
                borderRadius: '0.75rem',
                padding: '0.5rem 1rem',
                fontSize: '0.9375rem',
                fontWeight: 600,
                textDecoration: 'none',
              }}
            >
              Apply now
            </Link>
          </div>
        </nav>
      </Container>
    </header>
  );
}

export function SiteFooter() {
  return (
    <footer
      style={{
        backgroundColor: 'var(--colour-dark-navy, #102A72)',
        color: '#FFFFFF',
        padding: '3rem 0',
      }}
    >
      <Container size="xl">
        <Grid columns={4} gap={8}>
          <Stack gap={4}>
            <Seal size="md" variant="white" />
            <Tagline size="sm" variant="white" />
            <PoweredBy variant="white" />
          </Stack>
          {Object.entries(FOOTER_LINKS).map(([heading, links]) => (
            <Stack key={heading} gap={3}>
              <h2 style={{ fontWeight: 600, margin: 0, fontSize: '1rem' }}>{heading}</h2>
              {links.map(link => (
                <Link key={link.href} href={link.href} style={linkStyle}>
                  {link.label}
                </Link>
              ))}
            </Stack>
          ))}
        </Grid>
        <div
          style={{
            marginTop: '3rem',
            paddingTop: '2rem',
            borderTop: '1px solid rgba(255,255,255,0.1)',
            textAlign: 'center',
            color: 'rgba(255,255,255,0.8)',
            fontSize: '0.875rem',
          }}
        >
          © 2026 InnovaSci Open Academy. All rights reserved.
        </div>
      </Container>
    </footer>
  );
}

export function ButtonLink({
  href,
  children,
  variant = 'primary',
}: {
  href: string;
  children: ReactNode;
  variant?: 'primary' | 'outline' | 'light';
}) {
  const styles: Record<string, CSSProperties> = {
    primary: {
      backgroundColor: 'var(--colour-deep-blue, #035DF7)',
      color: '#FFFFFF',
      border: '2px solid var(--colour-deep-blue, #035DF7)',
    },
    outline: {
      backgroundColor: 'transparent',
      color: 'var(--colour-deep-blue, #035DF7)',
      border: '2px solid var(--colour-deep-blue, #035DF7)',
    },
    light: {
      backgroundColor: '#FFFFFF',
      color: 'var(--colour-dark-navy, #102A72)',
      border: '2px solid #FFFFFF',
    },
  };

  return (
    <Link
      href={href}
      style={{
        ...styles[variant],
        display: 'inline-flex',
        alignItems: 'center',
        justifyContent: 'center',
        height: '52px',
        padding: '0 2rem',
        borderRadius: '1rem',
        fontWeight: 600,
        fontSize: '1.125rem',
        textDecoration: 'none',
      }}
    >
      {children}
    </Link>
  );
}

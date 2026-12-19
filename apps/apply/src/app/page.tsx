'use client';

import { useRouter } from 'next/navigation';
import { Container, Section, Stack, Card, Button, Input, Seal, Tagline } from '@innovasci/ui';

export default function ApplyPage() {
  const router = useRouter();
  return (
    <>
      <Section variant="default" size="lg">
        <Container size="lg">
          <Stack
            gap={8}
            align="center"
            style={{ textAlign: 'center', maxWidth: '600px', margin: '0 auto' }}
          >
            <Seal size="xl" variant="colour" />
            <Tagline size="lg" variant="colour" />
            <h1
              style={{
                fontFamily: 'var(--font-display)',
                fontSize: '2.25rem',
                fontWeight: 700,
                color: 'var(--colour-text)',
                margin: 0,
              }}
            >
              Apply to InnovaSci Open Academy
            </h1>
            <p style={{ fontSize: '1.125rem', color: '#102A72', margin: 0 }}>
              Start your application for the July 2027 intake. 33 programme families across 3
              domains.
            </p>
          </Stack>
        </Container>
      </Section>

      <Section variant="alt" size="lg">
        <Container size="lg">
          <Card variant="elevated" padding="lg">
            <Stack gap={6}>
              <Stack gap={2} align="center" style={{ textAlign: 'center' }}>
                <h2
                  style={{
                    fontFamily: 'var(--font-display)',
                    fontSize: '1.5rem',
                    fontWeight: 700,
                    margin: 0,
                  }}
                >
                  Create Your Account
                </h2>
                <p style={{ color: '#102A72', margin: 0 }}>
                  Enter your email to begin the application process
                </p>
              </Stack>
              <Stack gap={4} style={{ maxWidth: '400px', margin: '0 auto' }}>
                <Input
                  label="Email Address"
                  type="email"
                  placeholder="you@example.com"
                  hint="We'll send a confirmation link to this email"
                />
                <Button fullWidth size="lg" variant="primary" onClick={() => router.push('/form')}>
                  Continue
                </Button>
              </Stack>
              <p
                style={{
                  textAlign: 'center',
                  fontSize: '0.875rem',
                  color: '#102A72',
                }}
              >
                By continuing, you agree to our{' '}
                <a href="/terms" style={{ color: 'var(--colour-primary)' }}>
                  Terms of Service
                </a>{' '}
                and{' '}
                <a href="/privacy" style={{ color: 'var(--colour-primary)' }}>
                  Privacy Policy
                </a>
                .
              </p>
            </Stack>
          </Card>
        </Container>
      </Section>

      <Section variant="default" size="lg">
        <Container size="xl">
          <Stack gap={6}>
            <h2
              style={{
                fontFamily: 'var(--font-display)',
                fontSize: '1.5rem',
                fontWeight: 700,
                margin: 0,
              }}
            >
              Application Process
            </h2>
            <div
              style={{
                display: 'grid',
                gridTemplateColumns: 'repeat(auto-fit, minmax(250px, 1fr))',
                gap: '1.5rem',
              }}
            >
              {[
                {
                  step: '1',
                  title: 'Create Account',
                  desc: 'Sign up with email and confirm your address',
                },
                {
                  step: '2',
                  title: 'Readiness Check',
                  desc: 'Complete the optional readiness assessment',
                },
                {
                  step: '3',
                  title: 'Application',
                  desc: 'Fill in your details and select your programme',
                },
                {
                  step: '4',
                  title: 'Documents',
                  desc: 'Upload required documents (ID, certificates)',
                },
                { step: '5', title: 'Submit', desc: 'Review and submit your application' },
                { step: '6', title: 'Decision', desc: 'Receive your admission decision' },
              ].map(item => (
                <Card key={item.step} variant="outlined" padding="lg">
                  <div style={{ display: 'flex', alignItems: 'center', gap: '1rem' }}>
                    <div
                      style={{
                        width: 40,
                        height: 40,
                        borderRadius: '50%',
                        backgroundColor: 'var(--colour-primary)',
                        color: 'white',
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'center',
                        fontWeight: 700,
                        fontSize: '1.125rem',
                      }}
                    >
                      {item.step}
                    </div>
                    <div>
                      <h3 style={{ fontWeight: 600, margin: 0 }}>{item.title}</h3>
                      <p
                        style={{
                          fontSize: '0.875rem',
                          color: '#102A72',
                          margin: '0.25rem 0 0 0',
                        }}
                      >
                        {item.desc}
                      </p>
                    </div>
                  </div>
                </Card>
              ))}
            </div>
          </Stack>
        </Container>
      </Section>
    </>
  );
}

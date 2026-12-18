'use client';

import { Container, Section, Stack, Grid, Card, Badge, Seal, Tagline } from '@innovasci/ui';
import { ButtonLink } from '@/components/SiteChrome';

export default function HomePage() {
  return (
    <>
      <main id="main-content">
        {/* Hero Section */}
        <Section variant="default" size="lg">
          <Container size="xl">
            <Stack
              gap={10}
              align="center"
              style={{ textAlign: 'center', maxWidth: '800px', margin: '0 auto' }}
            >
              <h1 className="sr-only">InnovaSci Open Academy</h1>
              <Seal size="xl" variant="colour" />
              <Tagline size="lg" variant="colour" />
              <p
                style={{
                  fontSize: '1.25rem',
                  color: 'rgba(16, 42, 114, 0.7)',
                  maxWidth: '600px',
                  margin: '0 auto',
                }}
              >
                Professional career programmes in computational sciences. Cohort-based learning with
                live sessions, recorded lessons, and hands-on projects.
              </p>
              <Stack direction="horizontal" gap={4} justify="center" style={{ marginTop: '1rem' }}>
                <ButtonLink href="/programmes">Explore Programmes</ButtonLink>
                <ButtonLink href="/apply" variant="outline">
                  Apply Now
                </ButtonLink>
              </Stack>
            </Stack>
          </Container>
        </Section>

        {/* Stats Section */}
        <Section variant="alt" size="md">
          <Container size="xl">
            <Grid columns={4} gap={6}>
              <Card variant="outlined" padding="lg">
                <Stack gap={2} align="center">
                  <p
                    style={{
                      fontFamily: 'var(--font-display)',
                      fontSize: '3rem',
                      fontWeight: 700,
                      color: 'var(--colour-primary)',
                      margin: 0,
                    }}
                  >
                    33
                  </p>
                  <p style={{ fontSize: '1rem', color: 'rgba(16, 42, 114, 0.7)', margin: 0 }}>
                    Programme Families
                  </p>
                </Stack>
              </Card>
              <Card variant="outlined" padding="lg">
                <Stack gap={2} align="center">
                  <p
                    style={{
                      fontFamily: 'var(--font-display)',
                      fontSize: '3rem',
                      fontWeight: 700,
                      color: 'var(--colour-primary)',
                      margin: 0,
                    }}
                  >
                    99
                  </p>
                  <p style={{ fontSize: '1rem', color: 'rgba(16, 42, 114, 0.7)', margin: 0 }}>
                    Levels Total
                  </p>
                </Stack>
              </Card>
              <Card variant="outlined" padding="lg">
                <Stack gap={2} align="center">
                  <p
                    style={{
                      fontFamily: 'var(--font-display)',
                      fontSize: '3rem',
                      fontWeight: 700,
                      color: 'var(--colour-primary)',
                      margin: 0,
                    }}
                  >
                    3
                  </p>
                  <p style={{ fontSize: '1rem', color: 'rgba(16, 42, 114, 0.7)', margin: 0 }}>
                    Domains
                  </p>
                </Stack>
              </Card>
              <Card variant="outlined" padding="lg">
                <Stack gap={2} align="center">
                  <p
                    style={{
                      fontFamily: 'var(--font-display)',
                      fontSize: '3rem',
                      fontWeight: 700,
                      color: 'var(--colour-primary)',
                      margin: 0,
                    }}
                  >
                    ₦50K
                  </p>
                  <p style={{ fontSize: '1rem', color: 'rgba(16, 42, 114, 0.7)', margin: 0 }}>
                    Per Level
                  </p>
                </Stack>
              </Card>
            </Grid>
          </Container>
        </Section>

        {/* Domains Section */}
        <Section variant="default" size="lg">
          <Container size="xl">
            <Stack gap={8}>
              <Stack gap={2} align="center" style={{ textAlign: 'center' }}>
                <h2
                  style={{
                    fontFamily: 'var(--font-display)',
                    fontSize: '2.25rem',
                    fontWeight: 700,
                    color: 'var(--colour-text)',
                    margin: 0,
                  }}
                >
                  Three Domains, 33 Programme Families
                </h2>
                <p style={{ fontSize: '1.125rem', color: 'rgba(16, 42, 114, 0.7)', margin: 0 }}>
                  Each domain distinguishes and separates the programmes under it, with its own
                  Programme Lead.
                </p>
              </Stack>
              <Grid columns={3} gap={6}>
                <Card variant="elevated" padding="lg">
                  <Stack gap={4}>
                    <div
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        gap: '0.75rem',
                        color: 'var(--colour-primary)',
                      }}
                    >
                      <svg
                        width="24"
                        height="24"
                        viewBox="0 0 24 24"
                        fill="none"
                        stroke="currentColor"
                        strokeWidth="2"
                      >
                        <path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z" />
                      </svg>
                      <h3
                        style={{
                          fontFamily: 'var(--font-display)',
                          fontSize: '1.5rem',
                          fontWeight: 700,
                          margin: 0,
                        }}
                      >
                        Computational Life Sciences
                      </h3>
                    </div>
                    <p style={{ color: '#102A72', margin: 0 }}>
                      11 programme families including Bioinformatics, Computational Biology,
                      Genomics, Systems Biology, and more.
                    </p>
                    <Badge variant="neutral" size="sm">
                      CLS Domain
                    </Badge>
                  </Stack>
                </Card>
                <Card variant="elevated" padding="lg">
                  <Stack gap={4}>
                    <div
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        gap: '0.75rem',
                        color: 'var(--colour-purple)',
                      }}
                    >
                      <svg
                        width="24"
                        height="24"
                        viewBox="0 0 24 24"
                        fill="none"
                        stroke="currentColor"
                        strokeWidth="2"
                      >
                        <circle cx="12" cy="12" r="10" />
                        <path d="M12 6v6l4 2" />
                      </svg>
                      <h3
                        style={{
                          fontFamily: 'var(--font-display)',
                          fontSize: '1.5rem',
                          fontWeight: 700,
                          margin: 0,
                        }}
                      >
                        Computational Molecular Sciences
                      </h3>
                    </div>
                    <p style={{ color: '#102A72', margin: 0 }}>
                      10 programme families including Quantum Chemistry, Molecular Modeling,
                      Materials Science, and Drug Discovery.
                    </p>
                    <Badge variant="default" size="sm">
                      CMS Domain
                    </Badge>
                  </Stack>
                </Card>
                <Card variant="elevated" padding="lg">
                  <Stack gap={4}>
                    <div
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        gap: '0.75rem',
                        color: 'var(--colour-deep-blue)',
                      }}
                    >
                      <svg
                        width="24"
                        height="24"
                        viewBox="0 0 24 24"
                        fill="none"
                        stroke="currentColor"
                        strokeWidth="2"
                      >
                        <path d="M12 2L2 7l10 5 10-5-10-5z" />
                        <path d="M2 17l10 5 10-5" />
                        <path d="M2 12l10 5 10-5" />
                      </svg>
                      <h3
                        style={{
                          fontFamily: 'var(--font-display)',
                          fontSize: '1.5rem',
                          fontWeight: 700,
                          margin: 0,
                        }}
                      >
                        Digital Agriculture
                      </h3>
                    </div>
                    <p style={{ color: '#102A72', margin: 0 }}>
                      12 programme families including Crop Science, Soil Science, Plant Breeding,
                      Precision Agriculture, and Agri-Robotics.
                    </p>
                    <Badge variant="neutral" size="sm">
                      DAS Domain
                    </Badge>
                  </Stack>
                </Card>
              </Grid>
            </Stack>
          </Container>
        </Section>

        {/* Features Section */}
        <Section variant="alt" size="lg">
          <Container size="xl">
            <Stack gap={8}>
              <Stack gap={2} align="center" style={{ textAlign: 'center' }}>
                <h2
                  style={{
                    fontFamily: 'var(--font-display)',
                    fontSize: '2.25rem',
                    fontWeight: 700,
                    color: 'var(--colour-text)',
                    margin: 0,
                  }}
                >
                  Why Choose InnovaSci Open Academy?
                </h2>
              </Stack>
              <Grid columns={3} gap={6}>
                <Card variant="outlined" padding="lg">
                  <Stack gap={3}>
                    <div
                      style={{
                        width: 48,
                        height: 48,
                        borderRadius: '12px',
                        backgroundColor: 'rgba(3, 93, 247, 0.1)',
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'center',
                        color: 'var(--colour-primary)',
                      }}
                    >
                      <svg
                        width="24"
                        height="24"
                        viewBox="0 0 24 24"
                        fill="none"
                        stroke="currentColor"
                        strokeWidth="2"
                      >
                        <path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2" />
                        <circle cx="9" cy="7" r="4" />
                        <path d="M23 21v-2a4 4 0 0 0-3-3.87" />
                        <path d="M16 3.13a4 4 0 0 1 0 7.75" />
                      </svg>
                    </div>
                    <h3
                      style={{
                        fontFamily: 'var(--font-display)',
                        fontSize: '1.25rem',
                        fontWeight: 700,
                        margin: 0,
                      }}
                    >
                      Cohort-Based Learning
                    </h3>
                    <p style={{ color: '#102A72', margin: 0 }}>
                      Learn alongside peers in structured 13-week levels with weekly live sessions
                      and fixed milestones.
                    </p>
                  </Stack>
                </Card>
                <Card variant="outlined" padding="lg">
                  <Stack gap={3}>
                    <div
                      style={{
                        width: 48,
                        height: 48,
                        borderRadius: '12px',
                        backgroundColor: 'rgba(120, 10, 250, 0.1)',
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'center',
                        color: 'var(--colour-purple)',
                      }}
                    >
                      <svg
                        width="24"
                        height="24"
                        viewBox="0 0 24 24"
                        fill="none"
                        stroke="currentColor"
                        strokeWidth="2"
                      >
                        <rect x="2" y="3" width="20" height="14" rx="2" />
                        <path d="M8 21h8" />
                        <path d="M12 17v4" />
                      </svg>
                    </div>
                    <h3
                      style={{
                        fontFamily: 'var(--font-display)',
                        fontSize: '1.25rem',
                        fontWeight: 700,
                        margin: 0,
                      }}
                    >
                      Hands-On Projects
                    </h3>
                    <p style={{ color: '#102A72', margin: 0 }}>
                      Every level includes a capstone project with mentorship, checkpoints, and
                      portfolio-ready outcomes.
                    </p>
                  </Stack>
                </Card>
                <Card variant="outlined" padding="lg">
                  <Stack gap={3}>
                    <div
                      style={{
                        width: 48,
                        height: 48,
                        borderRadius: '12px',
                        backgroundColor: 'rgba(58, 49, 248, 0.1)',
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'center',
                        color: 'var(--colour-electric-blue)',
                      }}
                    >
                      <svg
                        width="24"
                        height="24"
                        viewBox="0 0 24 24"
                        fill="none"
                        stroke="currentColor"
                        strokeWidth="2"
                      >
                        <polygon points="12 2 15.09 8.26 22 9.27 17 14.14 18.18 21.02 12 17.77 5.82 21.02 7 14.14 2 9.27 8.91 8.26 12 2" />
                      </svg>
                    </div>
                    <h3
                      style={{
                        fontFamily: 'var(--font-display)',
                        fontSize: '1.25rem',
                        fontWeight: 700,
                        margin: 0,
                      }}
                    >
                      Professional Certificates
                    </h3>
                    <p style={{ color: '#102A72', margin: 0 }}>
                      PKI-signed certificates and transcripts with public verification. Recognized
                      by employers globally.
                    </p>
                  </Stack>
                </Card>
              </Grid>
            </Stack>
          </Container>
        </Section>

        {/* CTA Section */}
        <Section variant="dark" size="lg">
          <Container size="lg">
            <Stack gap={6} align="center" style={{ textAlign: 'center' }}>
              <h2
                style={{
                  fontFamily: 'var(--font-display)',
                  fontSize: '2.25rem',
                  fontWeight: 700,
                  color: 'white',
                  margin: 0,
                }}
              >
                Ready to Start Your Journey?
              </h2>
              <p
                style={{
                  fontSize: '1.125rem',
                  color: 'rgba(255, 255, 255, 0.8)',
                  maxWidth: '600px',
                  margin: '0 auto',
                }}
              >
                Applications open for the July 2027 intake. Join 33 programme families across 3
                domains.
              </p>
              <Stack direction="horizontal" gap={4} justify="center">
                <ButtonLink href="/apply" variant="light">
                  Apply Now
                </ButtonLink>
                <ButtonLink href="/programmes" variant="light">
                  View Programmes
                </ButtonLink>
              </Stack>
            </Stack>
          </Container>
        </Section>
      </main>
    </>
  );
}

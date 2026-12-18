import Link from 'next/link';
import type { CSSProperties, ReactNode } from 'react';
import { Badge, Card, Grid, Stack } from '@innovasci/ui';
import {
  contactValue,
  formatDate,
  formatDateTime,
  formatMoney,
  groupCatalogue,
  groupIntakes,
  levelLabel,
  sortByStart,
  summariseEligibility,
} from '@/lib/publicContent.mjs';
import type {
  CatalogueRow,
  ContactRow,
  EntryRequirementRow,
  FeeRow,
  IntakeRow,
  IntakeWindowRow,
  LegalRow,
  ScholarshipRow,
  TimetableRow,
  WebinarRow,
} from '@/lib/content';

const MUTED = 'rgba(16, 42, 114, 0.72)';
const TEXT = '#102A72';

const th: CSSProperties = {
  textAlign: 'left',
  padding: '0.75rem',
  borderBottom: '2px solid rgba(16, 42, 114, 0.12)',
  color: TEXT,
  fontSize: '0.75rem',
  textTransform: 'uppercase',
  letterSpacing: '0.04em',
  whiteSpace: 'nowrap',
};

const td: CSSProperties = {
  padding: '0.75rem',
  borderBottom: '1px solid rgba(16, 42, 114, 0.08)',
  color: TEXT,
  verticalAlign: 'top',
};

function SectionHeading({ children }: { children: ReactNode }) {
  return (
    <h2
      style={{
        fontFamily: 'var(--font-display)',
        fontSize: '1.5rem',
        fontWeight: 700,
        color: TEXT,
        margin: 0,
      }}
    >
      {children}
    </h2>
  );
}

function EmptyState({ children }: { children: ReactNode }) {
  return (
    <Card variant="outlined" padding="lg">
      <p style={{ margin: 0, color: MUTED }}>{children}</p>
    </Card>
  );
}

function Table({ children }: { children: ReactNode }) {
  return (
    <div style={{ overflowX: 'auto' }}>
      <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: '0.9375rem' }}>
        {children}
      </table>
    </div>
  );
}

function statusVariant(status: string): 'default' | 'neutral' | 'warning' | 'info' {
  const value = status.toLowerCase();
  if (value === 'open') return 'default';
  if (value === 'started') return 'info';
  if (value === 'postponed' || value === 'consolidated') return 'warning';
  return 'neutral';
}

export function ProgrammeCatalogue({ rows }: { rows: CatalogueRow[] }) {
  const domains = groupCatalogue(rows);

  if (domains.length === 0) {
    return (
      <EmptyState>The programme catalogue is being updated. Please check again shortly.</EmptyState>
    );
  }

  return (
    <Stack gap={10}>
      {domains.map(domain => (
        <Stack key={domain.code} gap={5}>
          <Stack gap={1}>
            <Badge variant="neutral" size="sm">
              {domain.code}
            </Badge>
            <SectionHeading>{domain.name}</SectionHeading>
            <p style={{ margin: 0, color: MUTED }}>
              {domain.families.length} programme{' '}
              {domain.families.length === 1 ? 'family' : 'families'}
            </p>
          </Stack>

          <Grid columns={2} gap={5}>
            {domain.families.map(family => (
              <Card key={family.code} variant="outlined" padding="lg">
                <Stack gap={3}>
                  <h3 style={{ margin: 0, fontSize: '1.0625rem', fontWeight: 700, color: TEXT }}>
                    {family.name}
                  </h3>
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: '0.5rem' }}>
                    {family.levels.map(level => (
                      <Badge key={`${family.code}-${level.level}`} variant="neutral" size="sm">
                        {levelLabel(level.level)} · {level.weeks} weeks
                      </Badge>
                    ))}
                  </div>
                </Stack>
              </Card>
            ))}
          </Grid>
        </Stack>
      ))}
    </Stack>
  );
}

export function FeeSchedule({ rows }: { rows: FeeRow[] }) {
  if (rows.length === 0) {
    return (
      <EmptyState>
        The current fee schedule is being published. Please check again shortly.
      </EmptyState>
    );
  }

  const levels = [...new Set(rows.map(row => row.level))].sort(
    (a, b) =>
      ['beginner', 'intermediate', 'advanced'].indexOf(a) -
      ['beginner', 'intermediate', 'advanced'].indexOf(b)
  );
  const currencies = [...new Set(rows.map(row => row.currency))].sort();
  const byKey = new Map(rows.map(row => [`${row.level}|${row.currency}`, row]));

  return (
    <Stack gap={4}>
      <Table>
        <thead>
          <tr>
            <th style={th}>Level</th>
            {currencies.map(currency => (
              <th key={currency} style={th}>
                {currency}
              </th>
            ))}
            <th style={th}>Effective from</th>
          </tr>
        </thead>
        <tbody>
          {levels.map(level => {
            const effective = rows.find(row => row.level === level)?.effective_from;
            return (
              <tr key={level}>
                <th scope="row" style={{ ...td, fontWeight: 600 }}>
                  {levelLabel(level)}
                </th>
                {currencies.map(currency => {
                  const row = byKey.get(`${level}|${currency}`);
                  return (
                    <td key={currency} style={td}>
                      {row ? formatMoney(row.amount_minor, row.currency) : '—'}
                    </td>
                  );
                })}
                <td style={td}>{formatDate(effective)}</td>
              </tr>
            );
          })}
        </tbody>
      </Table>
      <p style={{ margin: 0, color: MUTED, fontSize: '0.875rem' }}>
        Fees are versioned. The amount charged always matches the amount quoted, and a price lock
        protects an existing quote for 24 hours.
      </p>
    </Stack>
  );
}

export function IntakeSchedule({
  windows,
  rows,
  webinars,
}: {
  windows: IntakeWindowRow[];
  rows: IntakeRow[];
  webinars: WebinarRow[];
}) {
  const grouped = groupIntakes(rows);
  const groupsById = new Map(grouped.map(group => [group.id, group]));
  const cards =
    windows.length > 0
      ? windows.map(window => ({
          id: window.intake_id,
          label: window.intake_label,
          startsOn: window.intake_starts_on,
          applicationsOpenOn: window.applications_open_on,
          group: groupsById.get(window.intake_id),
        }))
      : grouped.map(group => ({
          id: group.id,
          label: group.label,
          startsOn: group.startsOn,
          applicationsOpenOn: group.applicationsOpenOn,
          group,
        }));

  return (
    <Stack gap={8}>
      {cards.length === 0 ? (
        <EmptyState>Intake dates are being confirmed. Please check again shortly.</EmptyState>
      ) : (
        cards.map(card => (
          <Card key={card.id} variant="outlined" padding="lg">
            <Stack gap={4}>
              <Stack direction="horizontal" gap={3} justify="between" align="center" wrap>
                <h3 style={{ margin: 0, fontSize: '1.25rem', fontWeight: 700, color: TEXT }}>
                  {card.label}
                </h3>
                <Badge variant="neutral" size="sm">
                  Applications open {formatDate(card.applicationsOpenOn)}
                </Badge>
              </Stack>
              <p style={{ margin: 0, color: MUTED }}>
                Teaching starts {formatDate(card.startsOn)}.
              </p>
              {card.group ? (
                <>
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: '0.5rem' }}>
                    {Object.entries(card.group.counts).map(([status, count]) => (
                      <Badge key={status} variant={statusVariant(status)} size="sm">
                        {status}: {count}
                      </Badge>
                    ))}
                  </div>
                  <details>
                    <summary style={{ cursor: 'pointer', color: TEXT, fontWeight: 600 }}>
                      Programme families in this intake
                    </summary>
                    <div style={{ marginTop: '0.75rem', display: 'grid', gap: '0.5rem' }}>
                      {card.group.families.map(family => (
                        <div
                          key={`${card.id}-${family.code}`}
                          style={{
                            display: 'flex',
                            flexWrap: 'wrap',
                            justifyContent: 'space-between',
                            gap: '0.5rem',
                            borderBottom: '1px solid rgba(16, 42, 114, 0.08)',
                            paddingBottom: '0.5rem',
                          }}
                        >
                          <span style={{ color: TEXT }}>{family.name}</span>
                          <Badge variant={statusVariant(family.status)} size="sm">
                            {family.status}
                          </Badge>
                        </div>
                      ))}
                    </div>
                  </details>
                </>
              ) : null}
            </Stack>
          </Card>
        ))
      )}

      <Stack gap={4}>
        <SectionHeading>Open information sessions</SectionHeading>
        {webinars.length === 0 ? (
          <EmptyState>No public webinars are scheduled yet.</EmptyState>
        ) : (
          <Table>
            <thead>
              <tr>
                <th style={th}>Session</th>
                <th style={th}>Domain</th>
                <th style={th}>Starts</th>
                <th style={th}>Status</th>
              </tr>
            </thead>
            <tbody>
              {webinars.map(webinar => (
                <tr key={webinar.id}>
                  <td style={td}>{webinar.title}</td>
                  <td style={td}>{webinar.domain_name}</td>
                  <td style={td}>{formatDateTime(webinar.starts_at)}</td>
                  <td style={td}>
                    <Badge variant="info" size="sm">
                      {webinar.status}
                    </Badge>
                  </td>
                </tr>
              ))}
            </tbody>
          </Table>
        )}
      </Stack>
    </Stack>
  );
}

export function Timetable({ rows }: { rows: TimetableRow[] }) {
  const sessions = sortByStart(rows);

  if (sessions.length === 0) {
    return (
      <EmptyState>
        The public timetable appears here once a run is activated and its live sessions are
        scheduled.
      </EmptyState>
    );
  }

  return (
    <Table>
      <thead>
        <tr>
          <th style={th}>Course</th>
          <th style={th}>Programme family</th>
          <th style={th}>Intake</th>
          <th style={th}>Starts</th>
          <th style={th}>Ends</th>
          <th style={th}>Kind</th>
        </tr>
      </thead>
      <tbody>
        {sessions.map(session => (
          <tr key={session.id}>
            <td style={td}>{session.course_title}</td>
            <td style={td}>{session.family_name}</td>
            <td style={td}>{session.intake_label}</td>
            <td style={td}>{formatDateTime(session.starts_at)}</td>
            <td style={td}>{formatDateTime(session.ends_at)}</td>
            <td style={td}>{session.kind}</td>
          </tr>
        ))}
      </tbody>
    </Table>
  );
}

export function ScholarshipCatalogue({ rows }: { rows: ScholarshipRow[] }) {
  if (rows.length === 0) {
    return (
      <EmptyState>
        The scholarship catalogue is being updated. Please check again shortly.
      </EmptyState>
    );
  }

  return (
    <Grid columns={2} gap={5}>
      {rows.map(scholarship => {
        const eligibility = summariseEligibility(scholarship.eligibility);
        return (
          <Card key={scholarship.code} variant="outlined" padding="lg">
            <Stack gap={3}>
              <Badge variant="neutral" size="sm">
                {scholarship.type}
              </Badge>
              <h3 style={{ margin: 0, fontSize: '1.125rem', fontWeight: 700, color: TEXT }}>
                {scholarship.name}
              </h3>
              {scholarship.description ? (
                <p style={{ margin: 0, color: MUTED }}>{scholarship.description}</p>
              ) : null}
              {eligibility ? (
                <p style={{ margin: 0, color: MUTED, fontSize: '0.875rem' }}>{eligibility}</p>
              ) : null}
              <p style={{ margin: 0, color: TEXT, fontSize: '0.875rem' }}>
                Opens {formatDate(scholarship.opens_on)} · Closes{' '}
                {formatDate(scholarship.closes_on)}
              </p>
            </Stack>
          </Card>
        );
      })}
    </Grid>
  );
}

export function EntryRequirements({ rows }: { rows: EntryRequirementRow[] }) {
  if (rows.length === 0) {
    return (
      <EmptyState>Entry requirements are being updated. Please check again shortly.</EmptyState>
    );
  }

  const levels = [...new Set(rows.map(row => row.level))].sort(
    (a, b) =>
      ['beginner', 'intermediate', 'advanced'].indexOf(a) -
      ['beginner', 'intermediate', 'advanced'].indexOf(b)
  );

  return (
    <Stack gap={6}>
      {levels.map(level => (
        <Card key={level} variant="outlined" padding="lg">
          <Stack gap={3}>
            <h3 style={{ margin: 0, fontSize: '1.125rem', fontWeight: 700, color: TEXT }}>
              {levelLabel(level)} level
            </h3>
            <ol style={{ margin: 0, paddingLeft: '1.25rem', color: TEXT, lineHeight: 1.7 }}>
              {rows
                .filter(row => row.level === level)
                .sort((a, b) => a.position - b.position)
                .map(row => (
                  <li key={`${level}-${row.position}`}>{row.requirement}</li>
                ))}
            </ol>
          </Stack>
        </Card>
      ))}
    </Stack>
  );
}

export function LegalDocument({ code, rows }: { code: string; rows: LegalRow[] }) {
  const document = rows.find(row => row.code === code);

  if (!document) {
    return <EmptyState>This document is being updated. Please check again shortly.</EmptyState>;
  }

  // The three legal routes render their own registry row; an outbound link
  // would point back to the same page.
  const href = ['terms', 'privacy', 'cookies'].includes(document.code) ? null : document.url;

  return (
    <Card variant="outlined" padding="lg">
      <Stack gap={3}>
        <Badge variant="neutral" size="sm">
          Version {document.version}
        </Badge>
        <h3 style={{ margin: 0, fontSize: '1.25rem', fontWeight: 700, color: TEXT }}>
          {document.title}
        </h3>
        <p style={{ margin: 0, color: MUTED }}>
          Effective {formatDate(document.effective_from)}.
          {document.requires_acceptance
            ? ' Acceptance is recorded when you create an account or accept an offer.'
            : ''}
        </p>
        {href ? (
          <Link href={href} style={{ color: 'var(--colour-deep-blue, #035DF7)', fontWeight: 600 }}>
            Read the current {document.title}
          </Link>
        ) : (
          <p style={{ margin: 0, color: MUTED }}>This is the current published version.</p>
        )}
      </Stack>
    </Card>
  );
}

export function ContactDetails({ rows }: { rows: ContactRow[] }) {
  const email = contactValue(rows, 'email');
  const hours = contactValue(rows, 'hours');

  return (
    <Stack gap={5}>
      <Card variant="outlined" padding="lg">
        <Stack gap={3}>
          <h3 style={{ margin: 0, fontSize: '1.125rem', fontWeight: 700, color: TEXT }}>
            Talk to the Academy
          </h3>
          {email ? (
            <p style={{ margin: 0, color: TEXT }}>
              Email:{' '}
              <a href={`mailto:${email}`} style={{ color: 'var(--colour-deep-blue, #035DF7)' }}>
                {email}
              </a>
            </p>
          ) : null}
          {hours ? <p style={{ margin: 0, color: MUTED }}>Office hours: {hours}</p> : null}
          <p style={{ margin: 0, color: MUTED }}>
            For an application, use the{' '}
            <Link href="/apply" style={{ color: 'var(--colour-deep-blue, #035DF7)' }}>
              applicant portal
            </Link>
            . To check a certificate, use the{' '}
            <Link href="/verify" style={{ color: 'var(--colour-deep-blue, #035DF7)' }}>
              verification page
            </Link>
            .
          </p>
        </Stack>
      </Card>
    </Stack>
  );
}

export function VerificationCallout() {
  return (
    <Card variant="outlined" padding="lg">
      <Stack gap={3}>
        <h3 style={{ margin: 0, fontSize: '1.125rem', fontWeight: 700, color: TEXT }}>
          Verify a certificate or transcript
        </h3>
        <p style={{ margin: 0, color: MUTED }}>
          Every document is checked by its reference number. A name search is never used.
        </p>
        <Link href="/verify" style={{ color: 'var(--colour-deep-blue, #035DF7)', fontWeight: 600 }}>
          Open certificate verification
        </Link>
      </Stack>
    </Card>
  );
}

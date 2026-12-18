'use client';

import * as React from 'react';
import { createStaffAccount } from '@innovasci/auth/client';
import { AuthProvider, useAuth } from '@innovasci/auth/hooks';
import type { OrgUnitType, RoleType } from '@innovasci/auth';
import {
  Alert,
  Button,
  Card,
  Container,
  Input,
  Section,
  Stack,
  colours,
  spacing,
  typography,
} from '@innovasci/ui';

const ROLES: Array<{ value: RoleType; label: string }> = [
  { value: 'SuperAdmin', label: 'SuperAdmin' },
  { value: 'SystemAdmin', label: 'SystemAdmin' },
  { value: 'AcademicDirector', label: 'Academic Director' },
  { value: 'ProgrammeLead', label: 'Programme Lead' },
  { value: 'Instructor', label: 'Instructor' },
  { value: 'MentorTA', label: 'Mentor / Teaching Assistant' },
  { value: 'AssociateModerator', label: 'Associate Moderator' },
  { value: 'AdmissionOfficer', label: 'Admission Officer' },
  { value: 'ExaminationOfficer', label: 'Examination Officer' },
  { value: 'Registrar', label: 'Registrar' },
  { value: 'FinanceOfficer', label: 'Finance Officer' },
  { value: 'CurriculumQualityLead', label: 'Curriculum and Quality Lead' },
  { value: 'CareerServicesOfficer', label: 'Career Services Officer' },
  { value: 'AlumniCommsOfficer', label: 'Alumni and Communications Officer' },
  { value: 'Support', label: 'Support' },
  { value: 'DataProtectionOfficer', label: 'Data Protection Officer' },
];

const ORG_UNITS: Array<{ value: OrgUnitType; label: string }> = [
  { value: 'Academy', label: 'Academy' },
  { value: 'Domain', label: 'Domain' },
  { value: 'ProgrammeFamily', label: 'Programme family' },
  { value: 'Programme', label: 'Programme' },
  { value: 'Course', label: 'Course' },
  { value: 'Cohort', label: 'Cohort' },
  { value: 'Section', label: 'Section' },
];

const PLATFORM_ROLES = new Set<RoleType>(['SuperAdmin', 'SystemAdmin']);
const OUTSIDE_ROLES = new Set<RoleType>(['Instructor', 'MentorTA', 'AssociateModerator']);

const labelStyle: React.CSSProperties = {
  display: 'block',
  marginBottom: spacing[1],
  color: colours.darkNavy,
  fontWeight: typography.fontWeight.semibold,
};

const selectStyle: React.CSSProperties = {
  width: '100%',
  padding: `${spacing[3]} ${spacing[4]}`,
  borderRadius: '0.5rem',
  border: '1px solid rgba(16, 42, 114, 0.2)',
  backgroundColor: colours.white,
  color: colours.darkNavy,
  fontSize: typography.fontSize.base,
};

const headingStyle: React.CSSProperties = {
  margin: 0,
  color: colours.darkNavy,
  fontFamily: typography.fontFamily.display.join(', '),
  fontSize: typography.fontSize['2xl'],
};

const bodyStyle: React.CSSProperties = {
  margin: 0,
  color: colours.darkNavy,
  opacity: 0.8,
};

function ClientOnly({ children }: { children: React.ReactNode }) {
  const [mounted, setMounted] = React.useState(false);
  React.useEffect(() => setMounted(true), []);
  if (!mounted) {
    return (
      <Section variant="default" size="lg">
        <Container size="md">
          <p style={bodyStyle}>Loading your staff access…</p>
        </Container>
      </Section>
    );
  }
  return <>{children}</>;
}

export default function TeamPage() {
  return (
    <ClientOnly>
      <AuthProvider>
        <TeamContent />
      </AuthProvider>
    </ClientOnly>
  );
}

function TeamContent() {
  const { loading, hasRole } = useAuth();
  const [email, setEmail] = React.useState('');
  const [legalName, setLegalName] = React.useState('');
  const [displayName, setDisplayName] = React.useState('');
  const [role, setRole] = React.useState<RoleType>('Instructor');
  const [orgUnitType, setOrgUnitType] = React.useState<OrgUnitType>('ProgrammeFamily');
  const [orgUnitId, setOrgUnitId] = React.useState('');
  const [scopeStart, setScopeStart] = React.useState('');
  const [scopeEnd, setScopeEnd] = React.useState('');
  const [busy, setBusy] = React.useState(false);
  const [error, setError] = React.useState<string | null>(null);
  const [success, setSuccess] = React.useState<string | null>(null);

  const isPlatformRole = PLATFORM_ROLES.has(role);
  const isOutsideRole = OUTSIDE_ROLES.has(role);
  const isSuperAdmin = hasRole('SuperAdmin');

  const submit = async (event: React.FormEvent) => {
    event.preventDefault();
    setBusy(true);
    setError(null);
    setSuccess(null);
    try {
      const result = await createStaffAccount({
        email: email.trim(),
        legal_name: legalName.trim(),
        display_name: displayName.trim() || undefined,
        role_type: role,
        org_unit_type: isPlatformRole ? undefined : orgUnitType,
        org_unit_id: isPlatformRole ? undefined : orgUnitId.trim(),
        scope_start_date: scopeStart || undefined,
        scope_end_date: scopeEnd || undefined,
      });
      if (result.error) throw result.error;
      setSuccess(
        `Invitation queued for ${email.trim()}. The staff member will receive sign-in details by email.`
      );
      setEmail('');
      setLegalName('');
      setDisplayName('');
      setOrgUnitId('');
      setScopeStart('');
      setScopeEnd('');
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : String(caught));
    } finally {
      setBusy(false);
    }
  };

  if (loading) {
    return (
      <Section variant="default" size="lg">
        <Container size="md">
          <p style={bodyStyle}>Loading your staff access…</p>
        </Container>
      </Section>
    );
  }

  if (!isSuperAdmin) {
    return (
      <Section variant="default" size="lg">
        <Container size="md">
          <Alert variant="warning" title="SuperAdmin only">
            Only a SuperAdmin can create or invite staff accounts.
          </Alert>
        </Container>
      </Section>
    );
  }

  return (
    <Section variant="default" size="lg">
      <Container size="md">
        <Stack gap={6}>
          <div>
            <h1 style={headingStyle}>Team</h1>
            <p style={bodyStyle}>
              Create a staff account. The invitation is queued in the Academy outbox; the new staff
              member signs in with the emailed temporary password, then sets a new password and
              enrols an authenticator and passkey.
            </p>
          </div>

          {error ? (
            <Alert variant="error" title="The invitation was not queued">
              {error}
            </Alert>
          ) : null}
          {success ? (
            <Alert variant="success" title="Invitation queued">
              {success}
            </Alert>
          ) : null}

          <Card variant="outlined" padding="lg">
            <form onSubmit={submit}>
              <Stack gap={4}>
                <Input
                  label="Work email"
                  type="email"
                  value={email}
                  onChange={event => setEmail(event.target.value)}
                  autoComplete="email"
                  required
                />
                <Input
                  label="Legal name"
                  value={legalName}
                  onChange={event => setLegalName(event.target.value)}
                  required
                />
                <Input
                  label="Display name (optional)"
                  value={displayName}
                  onChange={event => setDisplayName(event.target.value)}
                />

                <div>
                  <label htmlFor="role" style={labelStyle}>
                    Role
                  </label>
                  <select
                    id="role"
                    value={role}
                    onChange={event => setRole(event.target.value as RoleType)}
                    style={selectStyle}
                  >
                    {ROLES.map(option => (
                      <option key={option.value} value={option.value}>
                        {option.label}
                      </option>
                    ))}
                  </select>
                </div>

                {!isPlatformRole ? (
                  <>
                    <div>
                      <label htmlFor="org-unit-type" style={labelStyle}>
                        Scope type
                      </label>
                      <select
                        id="org-unit-type"
                        value={orgUnitType}
                        onChange={event => setOrgUnitType(event.target.value as OrgUnitType)}
                        style={selectStyle}
                      >
                        {ORG_UNITS.map(option => (
                          <option key={option.value} value={option.value}>
                            {option.label}
                          </option>
                        ))}
                      </select>
                    </div>
                    <Input
                      label="Scope ID"
                      value={orgUnitId}
                      onChange={event => setOrgUnitId(event.target.value)}
                      hint="UUID of the selected Academy, domain, family, programme, course, cohort or section."
                      required
                    />
                  </>
                ) : null}

                <Input
                  label={isOutsideRole ? 'Scope start date' : 'Scope start date (optional)'}
                  type="date"
                  value={scopeStart}
                  onChange={event => setScopeStart(event.target.value)}
                  required={isOutsideRole}
                />
                <Input
                  label={isOutsideRole ? 'Scope end date' : 'Scope end date (optional)'}
                  type="date"
                  value={scopeEnd}
                  onChange={event => setScopeEnd(event.target.value)}
                  required={isOutsideRole}
                />

                <Button type="submit" variant="primary" disabled={busy}>
                  {busy ? 'Queueing invitation…' : 'Create and invite'}
                </Button>
              </Stack>
            </form>
          </Card>
        </Stack>
      </Container>
    </Section>
  );
}

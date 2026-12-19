'use client';

import * as React from 'react';
import { useRouter } from 'next/navigation';
import { getClient } from '@innovasci/auth/client';
import { Alert, Button, Card, Container, Input, Section, Select, Stack } from '@innovasci/ui';

type Run = {
  level_run_id: string;
  family_id: string;
  family_name: string;
  intake_label: string;
  level: string;
  kind: string;
  starts_on: string;
};

export default function ApplyFormPage() {
  const router = useRouter();
  const [email, setEmail] = React.useState('');
  const [signedIn, setSignedIn] = React.useState(false);
  const [runs, setRuns] = React.useState<Run[]>([]);
  const [runId, setRunId] = React.useState('');
  const [entryLevel, setEntryLevel] = React.useState('beginner');
  const [dob, setDob] = React.useState('');
  const [country, setCountry] = React.useState('NG');
  const [promo, setPromo] = React.useState('');
  const [referral, setReferral] = React.useState('');
  const [message, setMessage] = React.useState<string | null>(null);
  const [error, setError] = React.useState<string | null>(null);
  const [busy, setBusy] = React.useState(false);

  React.useEffect(() => {
    const supabase = getClient();
    supabase.auth.getSession().then(({ data }) => setSignedIn(Boolean(data.session)));
    const { data: sub } = supabase.auth.onAuthStateChange((_event, session) =>
      setSignedIn(Boolean(session))
    );
    return () => sub.subscription.unsubscribe();
  }, []);

  React.useEffect(() => {
    if (!signedIn) return;
    getClient()
      .from('public_level_runs')
      .select('*')
      .order('starts_on')
      .then(({ data, error: loadError }) => {
        if (loadError) setError(loadError.message);
        else setRuns((data ?? []) as Run[]);
      });
  }, [signedIn]);

  async function sendLink(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    setMessage(null);
    const { error: sendError } = await getClient().auth.signInWithOtp({
      email,
      options: { emailRedirectTo: window.location.href },
    });
    setBusy(false);
    if (sendError) setError(sendError.message);
    else setMessage('Check your email for the sign-in link.');
  }

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    const run = runs.find(item => item.level_run_id === runId);
    if (!run) {
      setError('Choose a run.');
      return;
    }
    setBusy(true);
    setError(null);
    setMessage(null);
    const { data, error: submitError } = await getClient().rpc('start_application', {
      p_family_id: run.family_id,
      p_level_run_id: run.level_run_id,
      p_entry_level: entryLevel,
      p_date_of_birth: dob || null,
      p_country_code: country || null,
      p_source: 'apply',
      p_utm: {},
      p_promo_code: promo || null,
      p_referral_code: referral || null,
    });
    setBusy(false);
    if (submitError) setError(submitError.message);
    else {
      setMessage(`Application started. Reference: ${data}`);
      router.refresh();
    }
  }

  return (
    <Section variant="default" size="lg">
      <Container size="md">
        <Stack gap={6}>
          <h1>Apply to InnovaSci Open Academy</h1>
          {error && <Alert variant="error">{error}</Alert>}
          {message && <Alert variant="success">{message}</Alert>}
          {!signedIn ? (
            <Card variant="elevated" padding="lg">
              <form onSubmit={sendLink}>
                <Stack gap={4}>
                  <Input
                    label="Email Address"
                    type="email"
                    value={email}
                    onChange={event => setEmail(event.target.value)}
                    required
                  />
                  <Button type="submit" disabled={busy}>
                    Send sign-in link
                  </Button>
                </Stack>
              </form>
            </Card>
          ) : (
            <Card variant="elevated" padding="lg">
              <form onSubmit={submit}>
                <Stack gap={4}>
                  <Select
                    label="Programme run"
                    value={runId}
                    onChange={event => setRunId(event.target.value)}
                    required
                    options={[
                      { value: '', label: 'Choose a run' },
                      ...runs.map(run => ({
                        value: run.level_run_id,
                        label: `${run.family_name} · ${run.intake_label} · ${run.level}`,
                      })),
                    ]}
                  />
                  <Select
                    label="Entry level"
                    value={entryLevel}
                    onChange={event => setEntryLevel(event.target.value)}
                    options={[
                      { value: 'beginner', label: 'Beginner' },
                      { value: 'intermediate', label: 'Intermediate (direct entry)' },
                      { value: 'advanced', label: 'Advanced (direct entry)' },
                    ]}
                  />
                  <Input
                    label="Date of birth"
                    type="date"
                    value={dob}
                    onChange={event => setDob(event.target.value)}
                  />
                  <Input
                    label="Country code"
                    value={country}
                    onChange={event => setCountry(event.target.value)}
                    maxLength={2}
                  />
                  <Input
                    label="Promo code (optional)"
                    value={promo}
                    onChange={event => setPromo(event.target.value)}
                  />
                  <Input
                    label="Referral code (optional)"
                    value={referral}
                    onChange={event => setReferral(event.target.value)}
                  />
                  <Button type="submit" disabled={busy}>
                    Start application
                  </Button>
                </Stack>
              </form>
            </Card>
          )}
        </Stack>
      </Container>
    </Section>
  );
}

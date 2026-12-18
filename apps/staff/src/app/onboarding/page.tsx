'use client';

import * as React from 'react';
import Image from 'next/image';
import { useRouter } from 'next/navigation';
import { getClient } from '@innovasci/auth/client';
import { useMFA } from '@innovasci/auth/hooks';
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

type Step = 'totp' | 'webauthn' | 'password';

const headingStyle: React.CSSProperties = {
  margin: 0,
  color: colours.darkNavy,
  fontFamily: typography.fontFamily.display.join(', '),
  fontSize: typography.fontSize['2xl'],
};

const sectionHeadingStyle: React.CSSProperties = {
  margin: 0,
  color: colours.darkNavy,
  fontFamily: typography.fontFamily.display.join(', '),
  fontSize: typography.fontSize.xl,
};

const bodyStyle: React.CSSProperties = {
  margin: 0,
  color: colours.darkNavy,
  opacity: 0.8,
};

function errorMessage(value: unknown): string {
  return value instanceof Error ? value.message : String(value);
}

function ClientOnly({ children }: { children: React.ReactNode }) {
  const [mounted, setMounted] = React.useState(false);
  React.useEffect(() => setMounted(true), []);
  if (!mounted) {
    return (
      <Section variant="default" size="lg">
        <Container size="sm">
          <p style={bodyStyle}>Preparing your staff onboarding…</p>
        </Container>
      </Section>
    );
  }
  return <>{children}</>;
}

export default function OnboardingPage() {
  return (
    <ClientOnly>
      <OnboardingContent />
    </ClientOnly>
  );
}

function OnboardingContent() {
  const router = useRouter();
  const supabase = getClient();
  const { enrollTOTP, verifyTOTP, enrollWebAuthn } = useMFA();
  const started = React.useRef(false);
  const [step, setStep] = React.useState<Step>('totp');
  const [qr, setQr] = React.useState<string | null>(null);
  const [secret, setSecret] = React.useState<string | null>(null);
  const [factorId, setFactorId] = React.useState<string | null>(null);
  const [code, setCode] = React.useState('');
  const [password, setPassword] = React.useState('');
  const [confirm, setConfirm] = React.useState('');
  const [error, setError] = React.useState<string | null>(null);
  const [busy, setBusy] = React.useState(false);

  React.useEffect(() => {
    if (started.current) return;
    started.current = true;
    let mounted = true;

    (async () => {
      const {
        data: { user },
      } = await supabase.auth.getUser();
      if (!mounted) return;
      if (!user) {
        router.replace('/signin');
        return;
      }

      const { data: staff } = await supabase
        .from('my_staff_account')
        .select('status')
        .eq('user_id', user.id)
        .single();
      if (!mounted) return;
      if (staff?.status === 'active') {
        router.replace('/notices');
        return;
      }

      const { data, error: enrollError } = await enrollTOTP();
      if (!mounted) return;
      if (enrollError) {
        setError(errorMessage(enrollError));
        return;
      }
      if (data?.totp) {
        setQr(data.totp.qr_code);
        setSecret(data.totp.secret);
        setFactorId(data.id);
      }
    })();

    return () => {
      mounted = false;
    };
  }, [enrollTOTP, router, supabase]);

  const verify = async (event: React.FormEvent) => {
    event.preventDefault();
    if (!factorId) return;
    setBusy(true);
    setError(null);
    try {
      const { error: verifyError } = await verifyTOTP(factorId, code.trim());
      if (verifyError) throw verifyError;
      setStep('webauthn');
    } catch (caught) {
      setError(errorMessage(caught));
    } finally {
      setBusy(false);
    }
  };

  const startWebAuthn = async () => {
    setBusy(true);
    setError(null);
    try {
      const { error: enrollError } = await enrollWebAuthn();
      if (enrollError) throw enrollError;
      setStep('password');
    } catch (caught) {
      setError(errorMessage(caught));
    } finally {
      setBusy(false);
    }
  };

  const complete = async (event: React.FormEvent) => {
    event.preventDefault();
    if (password.length < 12) {
      setError('Use at least 12 characters for the new password.');
      return;
    }
    if (password !== confirm) {
      setError('The passwords do not match.');
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const { error: updateError } = await supabase.auth.updateUser({ password });
      if (updateError) throw updateError;
      const { error: activateError } = await supabase.rpc('complete_staff_onboarding');
      if (activateError) throw activateError;
      await supabase.auth.refreshSession();
      router.replace('/notices');
      router.refresh();
    } catch (caught) {
      setError(errorMessage(caught));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Section variant="default" size="lg">
      <Container size="sm">
        <Stack gap={6}>
          <div>
            <h1 style={headingStyle}>Finish setting up your staff account</h1>
            <p style={bodyStyle}>
              Complete all three steps. Your account activates only after the authenticator and
              passkey are verified and a new password is set.
            </p>
          </div>

          {error ? (
            <Alert variant="error" title="Onboarding could not continue">
              {error}
            </Alert>
          ) : null}

          {step === 'totp' ? (
            <Card variant="outlined" padding="lg">
              <Stack gap={4}>
                <h2 style={sectionHeadingStyle}>1. Authenticator app</h2>
                <p style={bodyStyle}>
                  Scan this QR code with an authenticator app, then enter the six-digit code.
                </p>
                {qr ? (
                  <Image
                    src={qr}
                    alt="Authenticator QR code"
                    width={220}
                    height={220}
                    unoptimized
                    style={{ alignSelf: 'center' }}
                  />
                ) : (
                  <p style={bodyStyle}>Preparing the authenticator enrolment…</p>
                )}
                {secret ? (
                  <p style={bodyStyle}>
                    Manual key: <code>{secret}</code>
                  </p>
                ) : null}
                <form onSubmit={verify}>
                  <Stack gap={3}>
                    <Input
                      label="Six-digit code"
                      value={code}
                      onChange={event => setCode(event.target.value)}
                      inputMode="numeric"
                      autoComplete="one-time-code"
                      required
                    />
                    <Button type="submit" variant="primary" disabled={busy || !factorId}>
                      {busy ? 'Verifying…' : 'Verify code'}
                    </Button>
                  </Stack>
                </form>
              </Stack>
            </Card>
          ) : null}

          {step === 'webauthn' ? (
            <Card variant="outlined" padding="lg">
              <Stack gap={4}>
                <h2 style={sectionHeadingStyle}>2. Passkey or security key</h2>
                <p style={bodyStyle}>
                  Register a passkey or security key. This is required for privileged staff roles.
                </p>
                <Button type="button" variant="primary" onClick={startWebAuthn} disabled={busy}>
                  {busy ? 'Waiting for the passkey…' : 'Enrol passkey'}
                </Button>
              </Stack>
            </Card>
          ) : null}

          {step === 'password' ? (
            <Card variant="outlined" padding="lg">
              <Stack gap={4}>
                <h2 style={sectionHeadingStyle}>3. New password</h2>
                <form onSubmit={complete}>
                  <Stack gap={3}>
                    <Input
                      label="New password"
                      type="password"
                      value={password}
                      onChange={event => setPassword(event.target.value)}
                      autoComplete="new-password"
                      required
                    />
                    <Input
                      label="Confirm password"
                      type="password"
                      value={confirm}
                      onChange={event => setConfirm(event.target.value)}
                      autoComplete="new-password"
                      required
                    />
                    <Button type="submit" variant="primary" disabled={busy}>
                      {busy ? 'Activating…' : 'Activate my account'}
                    </Button>
                  </Stack>
                </form>
              </Stack>
            </Card>
          ) : null}
        </Stack>
      </Container>
    </Section>
  );
}

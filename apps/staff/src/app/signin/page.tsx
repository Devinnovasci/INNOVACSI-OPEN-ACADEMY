'use client';

import React from 'react';
import { useRouter } from 'next/navigation';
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
import { getClient } from '@innovasci/auth/client';
import { formatRpcError } from '../../lib/noticeAdmin';

type Step = 'credentials' | 'mfa';

interface JwtClaims {
  mfa_verified?: boolean;
  staff?: boolean;
  aal?: string;
}

function decodeClaims(token: string): JwtClaims {
  try {
    const payload = token.split('.')[1];
    if (!payload) return {};
    const padded = payload
      .replace(/-/g, '+')
      .replace(/_/g, '/')
      .padEnd(Math.ceil(payload.length / 4) * 4, '=');
    const bytes = Uint8Array.from(atob(padded), char => char.charCodeAt(0));
    return JSON.parse(new TextDecoder().decode(bytes)) as JwtClaims;
  } catch {
    return {};
  }
}

export default function StaffSignInPage() {
  const router = useRouter();
  const [step, setStep] = React.useState<Step>('credentials');
  const [email, setEmail] = React.useState('');
  const [password, setPassword] = React.useState('');
  const [code, setCode] = React.useState('');
  const [factorId, setFactorId] = React.useState('');
  const [busy, setBusy] = React.useState(false);
  const [error, setError] = React.useState<string | null>(null);

  const finish = React.useCallback(async () => {
    const supabase = getClient();
    await supabase.auth.refreshSession();
    const {
      data: { user },
      error: userError,
    } = await supabase.auth.getUser();
    if (userError || !user) {
      throw new Error(userError?.message || 'The session is not valid.');
    }

    const {
      data: { session },
    } = await supabase.auth.getSession();
    const claims = decodeClaims(session?.access_token || '');
    if (claims.aal !== 'aal2' || !claims.mfa_verified) {
      throw new Error(
        'The session has not completed the staff second factor. Sign in again and enter your authenticator code.'
      );
    }

    const [profileResult, rolesResult, staffResult] = await Promise.all([
      supabase.from('my_profile').select('*').eq('user_id', user.id).single(),
      supabase.from('my_role_assignments').select('*').eq('status', 'active'),
      supabase.from('my_staff_account').select('*').eq('user_id', user.id).single(),
    ]);

    if (profileResult.error || !profileResult.data) {
      throw new Error(profileResult.error?.message || 'The staff profile was not found.');
    }
    if (profileResult.data.kind !== 'staff') {
      await supabase.auth.signOut();
      throw new Error('This account is not a staff account.');
    }
    if (staffResult.error || !staffResult.data) {
      throw new Error(staffResult.error?.message || 'The staff account was not found.');
    }
    if (staffResult.data.status !== 'active') {
      await supabase.auth.signOut();
      throw new Error(
        `This staff account is ${staffResult.data.status}. An administrator must complete the account and MFA enrolment before you can sign in.`
      );
    }
    const today = new Date().toISOString().slice(0, 10);
    const roles = (rolesResult.data || []).filter(
      (role: { scope_start_date: string; scope_end_date: string | null }) =>
        role.scope_start_date <= today && (!role.scope_end_date || role.scope_end_date >= today)
    );
    if (roles.length === 0) {
      await supabase.auth.signOut();
      throw new Error('This account has no active staff role.');
    }

    router.replace('/notices');
    router.refresh();
  }, [router]);

  const handleCredentials = async (event: React.FormEvent) => {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const supabase = getClient();
      const { error: signInError } = await supabase.auth.signInWithPassword({ email, password });
      if (signInError) throw signInError;

      const {
        data: { user },
      } = await supabase.auth.getUser();
      if (user) {
        const { data: staffAccount } = await supabase
          .from('my_staff_account')
          .select('status')
          .eq('user_id', user.id)
          .single();
        if (staffAccount?.status === 'pending') {
          router.replace('/onboarding');
          return;
        }
      }

      const { data: level, error: levelError } =
        await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
      if (levelError) throw levelError;

      if (level?.currentLevel === 'aal2') {
        await finish();
        return;
      }
      if (level?.nextLevel !== 'aal2') {
        await supabase.auth.signOut();
        throw new Error(
          'Staff access requires a verified authenticator. Ask the System Admin to complete your MFA enrolment.'
        );
      }

      const { data: factors, error: factorError } = await supabase.auth.mfa.listFactors();
      if (factorError) throw factorError;
      const totp = factors?.totp?.find(factor => factor.status === 'verified');
      if (!totp) {
        await supabase.auth.signOut();
        throw new Error(
          'This account has no authenticator enrolled. Ask the System Admin to complete your staff account and MFA enrolment.'
        );
      }
      setFactorId(totp.id);
      setStep('mfa');
    } catch (caught) {
      setError(formatRpcError(caught));
    } finally {
      setBusy(false);
    }
  };

  const handleMfa = async (event: React.FormEvent) => {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const supabase = getClient();
      const { data: challenge, error: challengeError } = await supabase.auth.mfa.challenge({
        factorId,
      });
      if (challengeError) throw challengeError;
      const { error: verifyError } = await supabase.auth.mfa.verify({
        factorId,
        challengeId: challenge.id,
        code,
      });
      if (verifyError) throw verifyError;
      await finish();
    } catch (caught) {
      setError(formatRpcError(caught));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Section variant="default" size="lg">
      <Container size="sm">
        <Stack gap={6}>
          <div style={{ textAlign: 'center' }}>
            <p
              style={{
                margin: 0,
                color: colours.deepBlue,
                fontSize: typography.fontSize.sm,
                fontWeight: typography.fontWeight.semibold,
                letterSpacing: typography.letterSpacing.wide,
                textTransform: 'uppercase',
              }}
            >
              InnovaSci Open Academy
            </p>
            <h1
              style={{
                margin: `${spacing[2]} 0 ${spacing[2]}`,
                fontFamily: typography.fontFamily.display.join(', '),
                fontSize: typography.fontSize['3xl'],
                color: colours.darkNavy,
              }}
            >
              Staff sign in
            </h1>
            <p style={{ margin: 0, color: colours.darkNavy }}>
              Staff accounts need a completed second factor. The notice administration screen is
              available to System Admins and notice approvers.
            </p>
          </div>

          <Card variant="elevated" padding="lg">
            {step === 'credentials' ? (
              <form onSubmit={handleCredentials}>
                <Stack gap={4}>
                  {error ? (
                    <Alert variant="error" title="Sign-in failed">
                      {error}
                    </Alert>
                  ) : null}
                  <Input
                    label="Staff email"
                    type="email"
                    autoComplete="username"
                    value={email}
                    onChange={event => setEmail(event.target.value)}
                    required
                  />
                  <Input
                    label="Password"
                    type="password"
                    autoComplete="current-password"
                    value={password}
                    onChange={event => setPassword(event.target.value)}
                    required
                  />
                  <Button type="submit" fullWidth size="lg" loading={busy}>
                    Continue
                  </Button>
                </Stack>
              </form>
            ) : (
              <form onSubmit={handleMfa}>
                <Stack gap={4}>
                  {error ? (
                    <Alert variant="error" title="Verification failed">
                      {error}
                    </Alert>
                  ) : null}
                  <Alert variant="info" title="Second factor">
                    Enter the current six-digit code from your authenticator app.
                  </Alert>
                  <Input
                    label="Authenticator code"
                    inputMode="numeric"
                    autoComplete="one-time-code"
                    pattern="[0-9]{6}"
                    maxLength={6}
                    value={code}
                    onChange={event => setCode(event.target.value.replace(/\D/g, ''))}
                    required
                  />
                  <Button type="submit" fullWidth size="lg" loading={busy}>
                    Verify and continue
                  </Button>
                  <Button
                    type="button"
                    variant="ghost"
                    onClick={() => {
                      setStep('credentials');
                      setCode('');
                      setError(null);
                    }}
                  >
                    Use a different account
                  </Button>
                </Stack>
              </form>
            )}
          </Card>
        </Stack>
      </Container>
    </Section>
  );
}

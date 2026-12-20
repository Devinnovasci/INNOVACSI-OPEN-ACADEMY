import type { SupabaseClient } from '@supabase/supabase-js';

/**
 * Second-factor helpers (D18, D103, Pack S4). The database enforces the enrolment
 * constraint; these helpers drive the sign-in flow in the app.
 */
export interface FactorSummary {
  id: string;
  friendlyName: string | null;
  factorType: string;
  status: string;
}

export async function listFactors(client: SupabaseClient): Promise<FactorSummary[]> {
  const { data, error } = await client.auth.mfa.listFactors();
  if (error) throw new Error(error.message);
  return (data?.all ?? []).map((factor) => ({
    id: factor.id,
    friendlyName: factor.friendly_name ?? null,
    factorType: factor.factor_type,
    status: factor.status,
  }));
}

export async function enrolTotp(client: SupabaseClient, friendlyName: string) {
  const { data, error } = await client.auth.mfa.enroll({
    factorType: 'totp',
    friendlyName,
  });
  if (error) throw new Error(error.message);
  return data;
}

export async function challengeAndVerify(client: SupabaseClient, factorId: string, code: string) {
  const challenge = await client.auth.mfa.challenge({ factorId });
  if (challenge.error) throw new Error(challenge.error.message);

  const verify = await client.auth.mfa.verify({
    factorId,
    challengeId: challenge.data.id,
    code,
  });
  if (verify.error) throw new Error(verify.error.message);
  return verify.data;
}

/** A session is aal2 only after the second step is completed. */
export function needsSecondFactor(assuranceLevel: string | null | undefined): boolean {
  return assuranceLevel !== 'aal2';
}

/**
 * D90 control 2: switching to Super Admin or System Admin needs a factor verified
 * within the configured window.
 */
export function factorIsFresh(verifiedAt: number | null | undefined, windowMinutes: number): boolean {
  if (!verifiedAt) return false;
  return Date.now() - verifiedAt * 1000 < windowMinutes * 60 * 1000;
}

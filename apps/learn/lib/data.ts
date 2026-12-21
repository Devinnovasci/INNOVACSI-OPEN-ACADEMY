import { redirect } from 'next/navigation';
import type { SupabaseClient } from '@supabase/supabase-js';
import { createServerSupabase, getCurrentUser } from '@innovasci/auth/server';

export interface StudentSession {
  client: SupabaseClient;
  user: { id: string; email?: string };
  profile: { user_id: string; display_name: string; account_kind: string; status: string };
}

/** A student reaches nothing without a completed second step (Master §25, CF4). */
export async function requireStudent(): Promise<StudentSession> {
  const client = createServerSupabase();
  const user = await getCurrentUser(client);
  if (!user) redirect('/sign-in');

  const { data: assurance } = await client.auth.mfa.getAuthenticatorAssuranceLevel();
  if (assurance?.currentLevel !== 'aal2') redirect('/sign-in/mfa');

  const { data: profile } = await client
    .schema('core')
    .from('profiles')
    .select('user_id, display_name, account_kind, status')
    .eq('user_id', user.id)
    .maybeSingle();

  if (!profile || profile.status !== 'active') redirect('/no-access');
  if (profile.account_kind !== 'student' && profile.account_kind !== 'alumnus') redirect('/no-access');

  return { client, user, profile };
}

/** Sponsor and employer accounts sign in with email and a one-time code, and see only their own records. */
export async function requirePortalSession(): Promise<StudentSession> {
  const client = createServerSupabase();
  const user = await getCurrentUser(client);
  if (!user) redirect('/sign-in');

  const { data: assurance } = await client.auth.mfa.getAuthenticatorAssuranceLevel();
  if (assurance?.currentLevel !== 'aal2') redirect('/sign-in/mfa');

  const { data: profile } = await client
    .schema('core')
    .from('profiles')
    .select('user_id, display_name, account_kind, status')
    .eq('user_id', user.id)
    .maybeSingle();

  if (!profile || profile.status !== 'active') redirect('/no-access');
  return { client, user, profile };
}

export async function getNav(client: SupabaseClient, app = 'learn') {
  const { data } = await client.schema('platform').rpc('nav_for', { p_app: app });
  return (data ?? []) as { label: string; route: string }[];
}

export async function getTagline(client: SupabaseClient): Promise<string> {
  const { data } = await client.schema('platform').from('institution_profile').select('tagline').maybeSingle();
  return (data?.tagline as string) ?? 'Learn without limits. Lead without fear.';
}

export async function getProgress(client: SupabaseClient, studentId: string) {
  const { data } = await client
    .schema('catalogue')
    .from('student_level_progress')
    .select('id, programme_id, level, level_run_id, status, result, access, orientation_completed_at')
    .eq('student_id', studentId)
    .order('level');
  return data ?? [];
}

export async function getInvoices(client: SupabaseClient, studentId: string) {
  const { data } = await client
    .schema('finance')
    .from('invoices')
    .select('id, number, level, status, currency, total, due_on, paid_at')
    .eq('student_id', studentId)
    .order('created_at', { ascending: false });
  return data ?? [];
}

export async function getDocuments(client: SupabaseClient, personId: string) {
  const { data } = await client
    .schema('credentials')
    .from('documents')
    .select('id, document_type, holder_name, reference, status, level, issued_at, superseded_by')
    .eq('person_id', personId)
    .order('issued_at', { ascending: false });
  return data ?? [];
}

export async function getConsents(client: SupabaseClient, personId: string) {
  const { data } = await client
    .schema('engage')
    .from('consents')
    .select('id, purpose, granted, granted_at, withdrawn_at')
    .eq('person', personId)
    .order('purpose');
  return data ?? [];
}

export async function getInbox(client: SupabaseClient) {
  const { data } = await client
    .schema('engage')
    .from('v_inbox')
    .select('id, class, subject, body, sent_at')
    .order('sent_at', { ascending: false })
    .limit(50);
  return data ?? [];
}

/** "On track" or "behind" is a plain label with an icon, never a colour alone (J §6). */
export function engagementLabel(progress: { status: string; result: string | null }[]): 'on track' | 'behind' {
  const stalled = progress.some((row) => row.status === 'paused' || row.status === 'failed');
  return stalled ? 'behind' : 'on track';
}

export function money(amount: number, currency: string): string {
  return new Intl.NumberFormat('en-GB', { style: 'currency', currency, maximumFractionDigits: 0 }).format(amount);
}

export function formatDate(value: string | null, timeZone = 'Africa/Lagos'): string {
  if (!value) return '—';
  return `${new Intl.DateTimeFormat('en-GB', { dateStyle: 'medium', timeZone }).format(new Date(value))} (${timeZone})`;
}

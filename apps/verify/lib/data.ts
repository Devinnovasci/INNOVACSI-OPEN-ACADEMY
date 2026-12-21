import { createClient, type SupabaseClient } from '@supabase/supabase-js';

export function publicClient(): SupabaseClient {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key) throw new Error('NEXT_PUBLIC_SUPABASE_URL and NEXT_PUBLIC_SUPABASE_ANON_KEY are required');
  return createClient(url, key, { auth: { persistSession: false } });
}

export interface Verified {
  reference: string;
  document_type: string;
  status: string;
  valid: boolean;
  holder: string;
  programme: string;
  level: string;
  issued_on: string;
  superseded_by: string | null;
  revoked_reason: string | null;
}

export async function verify(client: SupabaseClient, reference: string): Promise<Verified | null> {
  const { data } = await client.schema('credentials').rpc('verify', { p_reference: reference.trim() });
  const row = Array.isArray(data) ? data[0] : data;
  return (row as Verified | null) ?? null;
}

export async function getNav(client: SupabaseClient) {
  const { data } = await client.schema('platform').rpc('nav_for', { p_app: 'verify' });
  return (data ?? []) as { label: string; route: string }[];
}

export async function getTagline(client: SupabaseClient): Promise<string> {
  const { data } = await client.schema('platform').from('institution_profile').select('tagline').maybeSingle();
  return (data?.tagline as string) ?? 'Learn without limits. Lead without fear.';
}

import { createClient, type SupabaseClient } from '@supabase/supabase-js';

export function publicClient(): SupabaseClient {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key) throw new Error('NEXT_PUBLIC_SUPABASE_URL and NEXT_PUBLIC_SUPABASE_ANON_KEY are required');
  return createClient(url, key, { auth: { persistSession: false } });
}

export async function getNav(client: SupabaseClient) {
  const { data } = await client.schema('platform').rpc('nav_for', { p_app: 'apply' });
  return (data ?? []) as { label: string; route: string }[];
}

export async function getTagline(client: SupabaseClient): Promise<string> {
  const { data } = await client.schema('platform').from('institution_profile').select('tagline').maybeSingle();
  return (data?.tagline as string) ?? 'Learn without limits. Lead without fear.';
}

export async function getFamilies(client: SupabaseClient) {
  const { data } = await client.schema('catalogue').from('programme_families').select('id, name').order('name');
  return data ?? [];
}

export async function getIntakes(client: SupabaseClient) {
  const { data } = await client
    .schema('catalogue')
    .from('intakes')
    .select('id, year, kind, start_monday, status')
    .order('start_monday');
  return data ?? [];
}

/** The readiness check never blocks an application (CF9); it only records what was measured. */
export async function recordReadiness(
  client: SupabaseClient,
  input: {
    lead: string | null;
    browser: string;
    os: string;
    memoryMb: number;
    mbps: number;
    screen: string;
    camera: boolean;
    microphone: boolean;
  },
): Promise<string | null> {
  const { error } = await client.schema('admissions').rpc('record_readiness', {
    p_lead: input.lead,
    p_application: null,
    p_browser: input.browser,
    p_os: input.os,
    p_memory_mb: input.memoryMb,
    p_mbps: input.mbps,
    p_screen: input.screen,
    p_camera: input.camera,
    p_microphone: input.microphone,
    p_consent: true,
  });
  return error?.message ?? null;
}

export async function joinInterestList(
  client: SupabaseClient,
  contact: string,
  reason: string,
  programme: string | null,
): Promise<string | null> {
  const { error } = await client.schema('admissions').rpc('join_interest_list', {
    p_contact: contact,
    p_reason: reason,
    p_programme: programme,
  });
  return error?.message ?? null;
}

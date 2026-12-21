import { createClient, type SupabaseClient } from '@supabase/supabase-js';

/** The public site reads with the publishable key only; every rule comes from the database. */
export function publicClient(): SupabaseClient {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key) throw new Error('NEXT_PUBLIC_SUPABASE_URL and NEXT_PUBLIC_SUPABASE_ANON_KEY are required');
  return createClient(url, key, { auth: { persistSession: false } });
}

export interface InstitutionProfile {
  name: string;
  tagline: string;
  domain: string;
  powered_by: string;
  time_zone: string;
  language_of_instruction: string;
}

export async function getProfile(client: SupabaseClient): Promise<InstitutionProfile> {
  const { data } = await client.schema('platform').from('institution_profile').select('*').maybeSingle();
  return (
    (data as InstitutionProfile | null) ?? {
      name: 'InnovaSci Open Academy',
      tagline: 'Learn without limits. Lead without fear.',
      domain: 'innovasciopenacademy.com.ng',
      powered_by: 'InnovaSci',
      time_zone: 'Africa/Lagos',
      language_of_instruction: 'English',
    }
  );
}

export async function getNav(client: SupabaseClient) {
  const { data } = await client.schema('platform').rpc('nav_for', { p_app: 'www' });
  return (data ?? []) as { label: string; route: string }[];
}

export async function getPage(client: SupabaseClient, slug: string) {
  const { data } = await client
    .schema('platform')
    .from('public_pages')
    .select('slug, title, summary, body')
    .eq('slug', slug)
    .maybeSingle();
  return data as { slug: string; title: string; summary: string; body: { heading: string; paragraphs: string[] }[] } | null;
}

export async function getDomains(client: SupabaseClient) {
  const { data } = await client
    .schema('catalogue')
    .from('domains')
    .select('id, name, code')
    .order('name');
  return data ?? [];
}

export async function getFamilies(client: SupabaseClient) {
  const { data } = await client
    .schema('catalogue')
    .from('programme_families')
    .select('id, name, code, domain_id, status')
    .order('name');
  return data ?? [];
}

export async function getFamily(client: SupabaseClient, id: string) {
  const { data } = await client
    .schema('catalogue')
    .from('programme_families')
    .select('id, name, code, status, domain_id')
    .eq('id', id)
    .maybeSingle();
  return data;
}

export async function getLevels(client: SupabaseClient, familyId: string) {
  const { data } = await client
    .schema('catalogue')
    .from('programmes')
    .select('id, name, duration_months, levels(id, level, ordinal, published_at)')
    .eq('family_id', familyId);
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

export async function getStatusChip(client: SupabaseClient, familyId: string, intakeId: string) {
  const { data } = await client.schema('catalogue').rpc('family_status_for_intake', {
    p_family: familyId,
    p_intake: intakeId,
  });
  return (data as string | null) ?? 'Open';
}

export async function getFeeLines(client: SupabaseClient) {
  const { data } = await client
    .schema('finance')
    .from('fee_lines')
    .select('id, level, currency, amount, effective_from, version_no, scope_type')
    .is('superseded_by', null)
    .order('level')
    .order('effective_from', { ascending: false });
  return data ?? [];
}

export async function getCalendar(client: SupabaseClient) {
  const { data } = await client.schema('catalogue').rpc('calendar_events', {});
  return (data ?? []) as { title?: string; starts_on?: string; kind?: string }[];
}

export function chipTone(status: string): 'ok' | 'warn' | 'danger' | 'info' {
  if (status === 'Open') return 'ok';
  if (status === 'Consolidated') return 'warn';
  if (status === 'Postponed') return 'danger';
  return 'info';
}

export function money(amount: number, currency: string): string {
  return new Intl.NumberFormat('en-GB', { style: 'currency', currency, maximumFractionDigits: 0 }).format(amount);
}

/** Every time carries its zone label (J §4, D58); times are stored in UTC. */
export function formatDate(value: string | null, timeZone: string): string {
  if (!value) return '—';
  return `${new Intl.DateTimeFormat('en-GB', { dateStyle: 'medium', timeZone }).format(new Date(value))} (${timeZone})`;
}

export interface LegalDocument {
  code: string;
  title: string;
  version: number | null;
  published_on: string | null;
  body: string[];
}

/** Legal pages are versioned in ops.legal_versions, so a change is a new version, never an edit. */
export async function getLegalDocuments(client: SupabaseClient): Promise<LegalDocument[]> {
  const { data } = await client
    .schema('ops')
    .from('legal_documents')
    .select('code, title, sort_order')
    .order('sort_order');

  const documents = (data ?? []) as { code: string; title: string }[];
  const { data: versions } = await client
    .schema('ops')
    .from('legal_versions')
    .select('document_code, version, body_md, published_at');

  const latest = new Map<string, { version: number; body_md: string; published_at: string }>();
  for (const row of (versions ?? []) as { document_code: string; version: number; body_md: string; published_at: string }[]) {
    const current = latest.get(row.document_code);
    if (!current || row.version > current.version) latest.set(row.document_code, row);
  }

  return documents.map((document) => {
    const version = latest.get(document.code);
    return {
      code: document.code,
      title: document.title,
      version: version?.version ?? null,
      published_on: version?.published_at ? version.published_at.slice(0, 10) : null,
      body: version?.body_md.split(/\n{2,}/).map((part) => part.trim()).filter(Boolean) ?? [],
    };
  });
}

export async function getLegalDocument(client: SupabaseClient, code: string): Promise<LegalDocument | null> {
  const documents = await getLegalDocuments(client);
  return documents.find((document) => document.code === code) ?? null;
}

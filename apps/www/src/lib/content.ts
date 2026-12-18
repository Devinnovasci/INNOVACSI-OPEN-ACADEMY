import { cache } from 'react';

const SUPABASE_URL = process.env.NEXT_PUBLIC_SUPABASE_URL?.replace(/\/$/, '');
const SUPABASE_PUBLISHABLE_KEY = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;

export interface PublicPageRow {
  id: string;
  slug: string;
  title: string;
  published_at: string | null;
  is_data_rendered: boolean;
}

export interface PublicBlockRow {
  id: string;
  slug: string;
  position: number;
  kind: 'rich_text' | 'data';
  source: 'editorial' | 'data';
  data_key: string | null;
  body: string | null;
}

export interface CatalogueRow {
  domain_code: string;
  domain_name: string;
  family_code: string;
  family_name: string;
  programme_id: string;
  level: string;
  level_order: number;
  level_status: string;
  weeks: number;
}

export interface FeeRow {
  level: string;
  currency: string;
  amount_minor: number;
  effective_from: string;
  version: number;
}

export interface IntakeWindowRow {
  intake_id: string;
  intake_label: string;
  intake_starts_on: string;
  applications_open_on: string | null;
}

export interface IntakeRow {
  intake_id: string;
  intake_label: string;
  intake_starts_on: string;
  applications_open_on: string | null;
  family_id: string;
  family_code: string;
  family_name: string;
  domain_code: string;
  run_starts_on: string | null;
  status: string;
}

export interface WebinarRow {
  id: string;
  domain_code: string;
  domain_name: string;
  title: string;
  starts_at: string;
  ends_at: string;
  status: string;
}

export interface CourseRow {
  id: string;
  code: string;
  title: string;
  hours: number;
  language: string;
  software_env: string | null;
  hosted_alternative: string | null;
}

export interface EntryRequirementRow {
  level: string;
  position: number;
  requirement: string;
}

export interface ScholarshipRow {
  code: string;
  name: string;
  type: string;
  description: string | null;
  eligibility: Record<string, unknown> | null;
  opens_on: string | null;
  closes_on: string | null;
  fund_source: string;
}

export interface TimetableRow {
  id: string;
  family_code: string;
  family_name: string;
  intake_label: string;
  course_code: string;
  course_title: string;
  kind: string;
  starts_at: string;
  ends_at: string;
  status: string;
}

export interface ContactRow {
  key: string;
  value: unknown;
}

export interface LegalRow {
  code: string;
  version: string;
  title: string;
  url: string | null;
  effective_from: string;
  requires_acceptance: boolean;
}

async function apiGet<T>(view: string, query = ''): Promise<T[]> {
  if (!SUPABASE_URL || !SUPABASE_PUBLISHABLE_KEY) return [];

  try {
    const response = await fetch(`${SUPABASE_URL}/rest/v1/${view}?select=*${query}`, {
      headers: {
        Accept: 'application/json',
        apikey: SUPABASE_PUBLISHABLE_KEY,
        Authorization: `Bearer ${SUPABASE_PUBLISHABLE_KEY}`,
      },
      next: { revalidate: 300 },
    });
    if (!response.ok) return [];
    const data = (await response.json()) as unknown;
    return Array.isArray(data) ? (data as T[]) : [];
  } catch {
    return [];
  }
}

export const getPublicPage = cache(async (slug: string) => {
  const [pages, blocks] = await Promise.all([
    apiGet<PublicPageRow>('public_pages', `&slug=eq.${encodeURIComponent(slug)}`),
    apiGet<PublicBlockRow>(
      'public_page_blocks',
      `&slug=eq.${encodeURIComponent(slug)}&order=position.asc`
    ),
  ]);

  return { page: pages[0] ?? null, blocks };
});

export const getCatalogue = cache(() =>
  apiGet<CatalogueRow>('public_catalogue', '&order=domain_name.asc,family_name.asc,level_order.asc')
);

export const getFees = cache(() => apiGet<FeeRow>('public_fees', '&order=level.asc,currency.asc'));

export const getIntakes = cache(() =>
  apiGet<IntakeWindowRow>('public_intakes', '&order=intake_starts_on.asc')
);

export const getIntakeStatus = cache(() =>
  apiGet<IntakeRow>('family_intake_status', '&order=intake_starts_on.asc,family_name.asc')
);

export const getWebinars = cache(() =>
  apiGet<WebinarRow>('public_webinars', '&order=starts_at.asc')
);

export const getCourses = cache(() => apiGet<CourseRow>('public_courses', '&order=title.asc'));

export const getEntryRequirements = cache(() =>
  apiGet<EntryRequirementRow>('public_entry_requirements', '&order=level.asc,position.asc')
);

export const getScholarships = cache(() =>
  apiGet<ScholarshipRow>('public_scholarships', '&order=name.asc')
);

export const getTimetable = cache(() =>
  apiGet<TimetableRow>('public_timetable', '&order=starts_at.asc')
);

export const getContact = cache(() => apiGet<ContactRow>('public_contact', '&order=key.asc'));

export const getLegalDocuments = cache(() => apiGet<LegalRow>('legal_current', '&order=code.asc'));

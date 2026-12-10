/**
 * Pure helpers for the public website. Kept in plain JavaScript so the same
 * functions run in Next.js and in `node --test` without a build step.
 */

/** The only data keys a public page may render. */
export const APPROVED_DATA_KEYS = Object.freeze([
  'fees',
  'dates',
  'catalogue',
  'verification',
  'timetable',
  'entry_requirements',
  'scholarships',
  'legal',
  'contact',
]);

export const LEVEL_ORDER = Object.freeze(['beginner', 'intermediate', 'advanced']);

export function isApprovedDataKey(key) {
  return typeof key === 'string' && APPROVED_DATA_KEYS.includes(key);
}

function groupDigits(value) {
  return value.replace(/\B(?=(\d{3})+(?!\d))/g, ',');
}

/**
 * Fee amounts are stored in minor units (kobo or cents).
 * @param {number|string|null|undefined} amountMinor
 * @param {string|null|undefined} currency
 */
export function formatMoney(amountMinor, currency) {
  if (amountMinor === null || amountMinor === undefined || amountMinor === '') return '—';
  const amount = Number(amountMinor);
  if (!Number.isFinite(amount)) return '—';

  const major = amount / 100;
  const text = Number.isInteger(major) ? groupDigits(String(major)) : groupDigits(major.toFixed(2));
  const code = typeof currency === 'string' ? currency.toUpperCase() : '';
  const symbol = code === 'NGN' ? '₦' : code === 'USD' ? '$' : code ? `${code} ` : '';
  return `${symbol}${text}`;
}

function toDate(value) {
  if (value instanceof Date) return value;
  if (typeof value !== 'string' || value.length === 0) return null;
  const parsed = new Date(value.length === 10 ? `${value}T00:00:00Z` : value);
  return Number.isNaN(parsed.getTime()) ? null : parsed;
}

/** A calendar date, always rendered in UTC so a date-only value never shifts. */
export function formatDate(value) {
  const date = toDate(value);
  if (!date) return '—';
  return new Intl.DateTimeFormat('en-GB', {
    day: 'numeric',
    month: 'short',
    year: 'numeric',
    timeZone: 'UTC',
  }).format(date);
}

/** A timestamp, rendered in the Academy's West Africa Time. */
export function formatDateTime(value) {
  const date = toDate(value);
  if (!date) return '—';
  const text = new Intl.DateTimeFormat('en-GB', {
    day: 'numeric',
    month: 'short',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
    timeZone: 'Africa/Lagos',
  }).format(date);
  return `${text} WAT`;
}

/**
 * @param {Array<Record<string, unknown>>|null|undefined} rows
 * @returns {Array<{code: string, name: string, families: Array<{code: string, name: string, levels: Array<{level: string, order: number, weeks: number}>}>}>}
 */
export function groupCatalogue(rows) {
  const domains = new Map();

  for (const row of rows ?? []) {
    if (!row || typeof row !== 'object') continue;
    const domainCode = String(row.domain_code ?? '');
    const familyCode = String(row.family_code ?? '');
    if (!domainCode || !familyCode) continue;

    let domain = domains.get(domainCode);
    if (!domain) {
      domain = {
        code: domainCode,
        name: String(row.domain_name ?? domainCode),
        families: new Map(),
      };
      domains.set(domainCode, domain);
    }

    let family = domain.families.get(familyCode);
    if (!family) {
      family = { code: familyCode, name: String(row.family_name ?? familyCode), levels: [] };
      domain.families.set(familyCode, family);
    }

    family.levels.push({
      level: String(row.level ?? ''),
      order: Number(row.level_order ?? 0),
      weeks: Number(row.weeks ?? 0),
    });
  }

  return [...domains.values()]
    .map(domain => ({
      code: domain.code,
      name: domain.name,
      families: [...domain.families.values()]
        .map(family => ({
          ...family,
          levels: family.levels.sort((a, b) => a.order - b.order),
        }))
        .sort((a, b) => a.name.localeCompare(b.name)),
    }))
    .sort((a, b) => a.name.localeCompare(b.name));
}

/**
 * @param {Array<Record<string, unknown>>|null|undefined} rows
 */
export function groupIntakes(rows) {
  const intakes = new Map();

  for (const row of rows ?? []) {
    if (!row || typeof row !== 'object') continue;
    const id = String(row.intake_id ?? '');
    if (!id) continue;

    let intake = intakes.get(id);
    if (!intake) {
      intake = {
        id,
        label: String(row.intake_label ?? ''),
        startsOn: row.intake_starts_on ?? null,
        applicationsOpenOn: row.applications_open_on ?? null,
        families: [],
        counts: {},
      };
      intakes.set(id, intake);
    }

    const status = String(row.status ?? 'Open');
    intake.counts[status] = (intake.counts[status] ?? 0) + 1;
    intake.families.push({
      code: String(row.family_code ?? ''),
      name: String(row.family_name ?? row.family_code ?? ''),
      domain: String(row.domain_code ?? ''),
      status,
      runStartsOn: row.run_starts_on ?? null,
    });
  }

  return [...intakes.values()]
    .sort((a, b) => String(a.startsOn ?? '').localeCompare(String(b.startsOn ?? '')))
    .map(intake => ({
      ...intake,
      families: intake.families.sort((a, b) => a.name.localeCompare(b.name)),
    }));
}

const ELIGIBILITY_LABELS = {
  max_household_income_ngn: 'Maximum household income',
  min_previous_result_pct: 'Minimum previous result',
};

/** Turn a scholarship eligibility object into one readable line. */
export function summariseEligibility(eligibility) {
  if (!eligibility || typeof eligibility !== 'object' || Array.isArray(eligibility)) return '';

  return Object.entries(eligibility)
    .map(([key, value]) => {
      const label = ELIGIBILITY_LABELS[key] ?? key.replace(/_/g, ' ');
      if (key === 'max_household_income_ngn' && Number.isFinite(Number(value))) {
        return `${label}: ${formatMoney(Number(value) * 100, 'NGN')}`;
      }
      if (key === 'min_previous_result_pct' && Number.isFinite(Number(value))) {
        return `${label}: ${Number(value)}%`;
      }
      return `${label}: ${typeof value === 'object' ? JSON.stringify(value) : String(value)}`;
    })
    .join(' · ');
}

/** A stable, ascending timetable order. */
export function sortByStart(rows) {
  return [...(rows ?? [])].sort((a, b) =>
    String(a?.starts_at ?? '').localeCompare(String(b?.starts_at ?? ''))
  );
}

/** Read the text from a jsonb settings value returned by the API. */
export function settingText(value) {
  if (typeof value === 'string') return value;
  if (typeof value === 'number' || typeof value === 'boolean') return String(value);
  if (value && typeof value === 'object' && 'value' in value) return settingText(value.value);
  return '';
}

/** Pick one `academy.contact.*` row. */
export function contactValue(rows, name) {
  const key = `academy.contact.${name}`;
  const row = (rows ?? []).find(item => item && item.key === key);
  return row ? settingText(row.value) : '';
}

export function levelLabel(level) {
  const text = String(level ?? '');
  return text ? text.charAt(0).toUpperCase() + text.slice(1) : '';
}

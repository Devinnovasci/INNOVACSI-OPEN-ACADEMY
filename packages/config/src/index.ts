/**
 * InnovaSci Open Academy Configuration
 * Centralized configuration with Zod validation
 *
 * @package @innovasci/config
 * @version 0.0.0
 */

import { z } from 'zod';

// ============================================================
// ENVIRONMENT SCHEMA
// ============================================================

const EnvSchema = z.object({
  // App
  NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
  NEXT_PUBLIC_APP_URL: z.string().url(),
  NEXT_PUBLIC_APP_NAME: z.string().default('InnovaSci Open Academy'),

  // Supabase
  NEXT_PUBLIC_SUPABASE_URL: z.string().url(),
  NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: z.string().min(1),
  SUPABASE_SECRET_KEY: z.string().min(1),
  SUPABASE_JWT_SECRET: z.string().min(1),

  // Database
  DATABASE_URL: z.string().url().optional(),

  // Auth
  AUTH_REDIRECT_URL: z.string().url().optional(),
  AUTH_SITE_URL: z.string().url().optional(),

  // Email (Postmark)
  POSTMARK_API_KEY: z.string().min(1).optional(),
  POSTMARK_FROM_EMAIL: z.string().email().optional(),
  POSTMARK_FROM_NAME: z.string().optional(),

  // SMS (Termii)
  TERMII_API_KEY: z.string().min(1).optional(),
  TERMII_SENDER_ID: z.string().optional(),

  // Payments (Paystack)
  PAYSTACK_SECRET_KEY: z.string().min(1).optional(),
  PAYSTACK_PUBLIC_KEY: z.string().min(1).optional(),
  PAYSTACK_WEBHOOK_SECRET: z.string().min(1).optional(),

  // Video (Cloudflare Stream)
  CLOUDFLARE_STREAM_API_TOKEN: z.string().min(1).optional(),
  CLOUDFLARE_ACCOUNT_ID: z.string().min(1).optional(),

  // Storage (Cloudflare R2)
  CLOUDFLARE_R2_ACCOUNT_ID: z.string().min(1).optional(),
  CLOUDFLARE_R2_ACCESS_KEY_ID: z.string().min(1).optional(),
  CLOUDFLARE_R2_SECRET_ACCESS_KEY: z.string().min(1).optional(),
  CLOUDFLARE_R2_BUCKET: z.string().min(1).optional(),

  // Monitoring (Sentry)
  SENTRY_DSN: z.string().url().optional(),
  SENTRY_ORG: z.string().optional(),
  SENTRY_PROJECT: z.string().optional(),

  // Feature Flags
  NEXT_PUBLIC_FEATURE_PASSKEYS: z.coerce.boolean().default(false),
  NEXT_PUBLIC_FEATURE_AI: z.coerce.boolean().default(false),

  // Analytics
  NEXT_PUBLIC_ANALYTICS_ID: z.string().optional(),

  // Turnstile
  TURNSTILE_SITE_KEY: z.string().min(1).optional(),
  TURNSTILE_SECRET_KEY: z.string().min(1).optional(),
});

// ============================================================
// VALIDATED CONFIG
// ============================================================

let cachedConfig: z.infer<typeof EnvSchema> | null = null;

export function getConfig(): z.infer<typeof EnvSchema> {
  if (cachedConfig) return cachedConfig;

  // In browser, we only have NEXT_PUBLIC_* vars
  const isServer =
    typeof process !== 'undefined' && process.versions != null && process.versions.node != null;

  const env = {
    NODE_ENV: process.env.NODE_ENV,
    NEXT_PUBLIC_APP_URL: process.env.NEXT_PUBLIC_APP_URL,
    NEXT_PUBLIC_APP_NAME: process.env.NEXT_PUBLIC_APP_NAME,
    NEXT_PUBLIC_SUPABASE_URL: process.env.NEXT_PUBLIC_SUPABASE_URL,
    NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,
    SUPABASE_SECRET_KEY: isServer ? process.env.SUPABASE_SECRET_KEY : undefined,
    SUPABASE_JWT_SECRET: isServer ? process.env.SUPABASE_JWT_SECRET : undefined,
    DATABASE_URL: isServer ? process.env.DATABASE_URL : undefined,
    AUTH_REDIRECT_URL: process.env.AUTH_REDIRECT_URL,
    AUTH_SITE_URL: process.env.AUTH_SITE_URL,
    POSTMARK_API_KEY: isServer ? process.env.POSTMARK_API_KEY : undefined,
    POSTMARK_FROM_EMAIL: isServer ? process.env.POSTMARK_FROM_EMAIL : undefined,
    POSTMARK_FROM_NAME: isServer ? process.env.POSTMARK_FROM_NAME : undefined,
    TERMII_API_KEY: isServer ? process.env.TERMII_API_KEY : undefined,
    TERMII_SENDER_ID: isServer ? process.env.TERMII_SENDER_ID : undefined,
    PAYSTACK_SECRET_KEY: isServer ? process.env.PAYSTACK_SECRET_KEY : undefined,
    PAYSTACK_PUBLIC_KEY: process.env.PAYSTACK_PUBLIC_KEY,
    PAYSTACK_WEBHOOK_SECRET: isServer ? process.env.PAYSTACK_WEBHOOK_SECRET : undefined,
    CLOUDFLARE_STREAM_API_TOKEN: isServer ? process.env.CLOUDFLARE_STREAM_API_TOKEN : undefined,
    CLOUDFLARE_ACCOUNT_ID: isServer ? process.env.CLOUDFLARE_ACCOUNT_ID : undefined,
    CLOUDFLARE_R2_ACCOUNT_ID: isServer ? process.env.CLOUDFLARE_R2_ACCOUNT_ID : undefined,
    CLOUDFLARE_R2_ACCESS_KEY_ID: isServer ? process.env.CLOUDFLARE_R2_ACCESS_KEY_ID : undefined,
    CLOUDFLARE_R2_SECRET_ACCESS_KEY: isServer
      ? process.env.CLOUDFLARE_R2_SECRET_ACCESS_KEY
      : undefined,
    CLOUDFLARE_R2_BUCKET: isServer ? process.env.CLOUDFLARE_R2_BUCKET : undefined,
    SENTRY_DSN: process.env.SENTRY_DSN,
    SENTRY_ORG: process.env.SENTRY_ORG,
    SENTRY_PROJECT: process.env.SENTRY_PROJECT,
    NEXT_PUBLIC_FEATURE_PASSKEYS: process.env.NEXT_PUBLIC_FEATURE_PASSKEYS,
    NEXT_PUBLIC_FEATURE_AI: process.env.NEXT_PUBLIC_FEATURE_AI,
    NEXT_PUBLIC_ANALYTICS_ID: process.env.NEXT_PUBLIC_ANALYTICS_ID,
    TURNSTILE_SITE_KEY: process.env.TURNSTILE_SITE_KEY,
    TURNSTILE_SECRET_KEY: isServer ? process.env.TURNSTILE_SECRET_KEY : undefined,
  };

  const result = EnvSchema.safeParse(env);

  if (!result.success) {
    const errors = result.error.errors.map(e => `${e.path.join('.')}: ${e.message}`).join('\n');
    throw new Error(`Invalid environment configuration:\n${errors}`);
  }

  cachedConfig = result.data;
  return cachedConfig;
}

// ============================================================
// TYPED CONFIG ACCESSORS
// ============================================================

export const config = {
  get app() {
    const c = getConfig();
    return {
      env: c.NODE_ENV,
      url: c.NEXT_PUBLIC_APP_URL,
      name: c.NEXT_PUBLIC_APP_NAME,
      isDevelopment: c.NODE_ENV === 'development',
      isTest: c.NODE_ENV === 'test',
      isProduction: c.NODE_ENV === 'production',
    };
  },

  get supabase() {
    const c = getConfig();
    return {
      url: c.NEXT_PUBLIC_SUPABASE_URL,
      anonKey: c.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,
      serviceRoleKey: c.SUPABASE_SECRET_KEY,
      jwtSecret: c.SUPABASE_JWT_SECRET,
    };
  },

  get auth() {
    const c = getConfig();
    return {
      siteUrl: c.AUTH_SITE_URL || c.NEXT_PUBLIC_APP_URL,
      redirectUrl: c.AUTH_REDIRECT_URL || `${c.NEXT_PUBLIC_APP_URL}/auth/callback`,
    };
  },

  get email() {
    const c = getConfig();
    return {
      apiKey: c.POSTMARK_API_KEY,
      fromEmail: c.POSTMARK_FROM_EMAIL,
      fromName: c.POSTMARK_FROM_NAME || 'InnovaSci Open Academy',
    };
  },

  get sms() {
    const c = getConfig();
    return {
      apiKey: c.TERMII_API_KEY,
      senderId: c.TERMII_SENDER_ID || 'InnovaSci',
    };
  },

  get payments() {
    const c = getConfig();
    return {
      paystack: {
        secretKey: c.PAYSTACK_SECRET_KEY,
        publicKey: c.PAYSTACK_PUBLIC_KEY,
        webhookSecret: c.PAYSTACK_WEBHOOK_SECRET,
      },
    };
  },

  get video() {
    const c = getConfig();
    return {
      cloudflareStream: {
        apiToken: c.CLOUDFLARE_STREAM_API_TOKEN,
        accountId: c.CLOUDFLARE_ACCOUNT_ID,
      },
    };
  },

  get storage() {
    const c = getConfig();
    return {
      cloudflareR2: {
        accountId: c.CLOUDFLARE_R2_ACCOUNT_ID,
        accessKeyId: c.CLOUDFLARE_R2_ACCESS_KEY_ID,
        secretAccessKey: c.CLOUDFLARE_R2_SECRET_ACCESS_KEY,
        bucket: c.CLOUDFLARE_R2_BUCKET,
      },
    };
  },

  get monitoring() {
    const c = getConfig();
    return {
      sentry: {
        dsn: c.SENTRY_DSN,
        org: c.SENTRY_ORG,
        project: c.SENTRY_PROJECT,
      },
    };
  },

  get features() {
    const c = getConfig();
    return {
      passkeys: c.NEXT_PUBLIC_FEATURE_PASSKEYS,
      ai: c.NEXT_PUBLIC_FEATURE_AI,
    };
  },

  get analytics() {
    const c = getConfig();
    return {
      id: c.NEXT_PUBLIC_ANALYTICS_ID,
    };
  },

  get turnstile() {
    const c = getConfig();
    return {
      siteKey: c.TURNSTILE_SITE_KEY,
      secretKey: c.TURNSTILE_SECRET_KEY,
    };
  },
} as const;

// ============================================================
// SITE URL
// ============================================================

/**
 * The public origin for this deployment. Vercel supplies the deployment URL,
 * so a project without a custom domain never needs a hard-coded host.
 */
export function getSiteUrl(): string {
  const explicit = process.env.NEXT_PUBLIC_APP_URL?.trim();
  if (explicit) return explicit.replace(/\/$/, '');

  const vercel = process.env.VERCEL_PROJECT_PRODUCTION_URL || process.env.VERCEL_URL;
  if (vercel) return `https://${vercel.replace(/^https?:\/\//, '').replace(/\/$/, '')}`;

  return 'http://localhost:3000';
}

// ============================================================
// SUBDOMAIN CONFIG
// ============================================================

export const subdomains = {
  www: 'www',
  apply: 'apply',
  learn: 'learn',
  staff: 'staff',
  verify: 'verify',
  api: 'api',
} as const;

export function getSubdomainConfig(subdomain: string) {
  const baseDomain = getConfig()
    .NEXT_PUBLIC_APP_URL.replace(/^https?:\/\//, '')
    .replace(/^www\./, '');

  switch (subdomain) {
    case subdomains.www:
      return { name: 'Public Website', url: `https://${baseDomain}` };
    case subdomains.apply:
      return { name: 'Apply Portal', url: `https://${subdomains.apply}.${baseDomain}` };
    case subdomains.learn:
      return { name: 'Student Portal', url: `https://${subdomains.learn}.${baseDomain}` };
    case subdomains.staff:
      return { name: 'Staff Portal', url: `https://${subdomains.staff}.${baseDomain}` };
    case subdomains.verify:
      return { name: 'Verify Portal', url: `https://${subdomains.verify}.${baseDomain}` };
    case subdomains.api:
      return { name: 'API', url: `https://${subdomains.api}.${baseDomain}` };
    default:
      return { name: 'Unknown', url: `https://${subdomain}.${baseDomain}` };
  }
}

// ============================================================
// ROLE CONFIG
// ============================================================

export const roleConfig = {
  platformRoles: ['SuperAdmin', 'SystemAdmin'] as const,
  d18Roles: ['SuperAdmin', 'SystemAdmin', 'FinanceOfficer', 'Registrar'] as const,
  scopedRoles: [
    'AcademicDirector',
    'ProgrammeLead',
    'Instructor',
    'MentorTA',
    'AssociateModerator',
    'AdmissionOfficer',
    'ExaminationOfficer',
    'CurriculumQualityLead',
    'CareerServicesOfficer',
    'AlumniCommsOfficer',
    'Support',
    'DataProtectionOfficer',
  ] as const,
  forbiddenPairs: [
    ['ExaminationOfficer', 'FinanceOfficer'],
    ['ExaminationOfficer', 'Registrar'],
    ['FinanceOfficer', 'Registrar'],
    ['DataProtectionOfficer', 'AcademicDirector'],
    ['DataProtectionOfficer', 'FinanceOfficer'],
    ['DataProtectionOfficer', 'SystemAdmin'],
    ['DataProtectionOfficer', 'SuperAdmin'],
  ] as const,
  scopeRequiredRoles: ['Instructor', 'MentorTA', 'AssociateModerator'] as const,
} as const;

// ============================================================
// SETTINGS KEYS
// ============================================================

export const settingsKeys = {
  // Academy
  academyName: 'academy.name',
  academyTagline: 'academy.tagline',
  academyDomain: 'academy.domain',

  // Fees
  feeBeginner: 'fee.level.beginner',
  feeIntermediate: 'fee.level.intermediate',
  feeAdvanced: 'fee.level.advanced',
  feeCurrency: 'fee.currency',

  // Caps
  hardCap: 'cap.hard_per_programme',
  minBeginner: 'cap.min_beginner',

  // Consolidation
  consolidationDecisionDays: 'consolidation.decision_days_before',
  consolidationResponseDays: 'consolidation.response_days',
  consolidationNearestFamilyMap: 'consolidation.nearest_family_map',

  // Panel SLA
  panelSlaDays: 'panel.service_level.days',
  appealSlaDays: 'appeal.service_level.days',

  // Auth
  passkeysEnabled: 'auth.passkeys_enabled',

  // Academic
  weeklyHoursCap: 'weekly_hours_cap',
  levelHoursTotal: 'level_hours_total',
  repeatFeePercentage: 'repeat_fee_percentage',

  // Scholarships
  scholarshipMaxPercentage: 'scholarship.max_percentage_intake',
  scholarshipDirectorThreshold: 'scholarship.director_threshold',

  // Referral
  referralCreditAmount: 'referral.credit_amount',
  referralMaxPerIntake: 'referral.max_per_intake',
  referralAttributionDays: 'referral.attribution_days',

  // Refund
  refund100DaysBefore: 'refund.band.100_days_before',
  refund50FirstTwoWeeks: 'refund.band.50_first_two_weeks',

  // Teaching rates
  instructorFixed: 'teaching.rate.instructor_fixed',
  instructorPerStudent: 'teaching.rate.instructor_per_student',
  instructorLightMode: 'teaching.rate.instructor_light_mode',
  mentorFixed: 'teaching.rate.mentor_fixed',
  mentorPerStudent: 'teaching.rate.mentor_per_student',
  projectMarking: 'teaching.rate.project_marking',
  moderatorPerRemark: 'teaching.rate.moderator_per_remark',
  courseBuildFee: 'teaching.rate.course_build_fee',

  // Staff retainers
  retainerAcademicDirector: 'staff.retainer.academic_director',
  retainerProgrammeLead: 'staff.retainer.programme_lead',
  retainerExaminationOfficer: 'staff.retainer.examination_officer',
  retainerRegistrar: 'staff.retainer.registrar',
  retainerAdmissionOfficer: 'staff.retainer.admission_officer',
  retainerFinanceOfficer: 'staff.retainer.finance_officer',
  retainerCurriculumQualityLead: 'staff.retainer.curriculum_quality_lead',
  retainerSystemAdmin: 'staff.retainer.system_admin',
  retainerSupport: 'staff.retainer.support',
  retainerCareerServices: 'staff.retainer.career_services',
  retainerAlumniComms: 'staff.retainer.alumni_comms',
} as const;

// ============================================================
// EXPORTS
// ============================================================

export type EnvConfig = z.infer<typeof EnvSchema>;
export type Config = typeof config;

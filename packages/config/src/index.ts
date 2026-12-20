import type { SupabaseClient } from '@supabase/supabase-js';
import type { RoleType, SettingRow } from '@innovasci/schema-types';

/**
 * The one accessor for the settings registry (Architecture Pack S8).
 * Values are cached for a short time and the cache is dropped when the setting.changed
 * event arrives, so a change takes effect without a deployment.
 */
export interface SettingsAccessor {
  get<T = unknown>(key: string): Promise<T>;
  getInt(key: string): Promise<number>;
  getBool(key: string): Promise<boolean>;
  getText(key: string): Promise<string>;
  getNumber(key: string): Promise<number>;
  invalidate(key?: string): void;
  rows(): Promise<SettingRow[]>;
}

const CACHE_TTL_MS = 30_000;

export function createSettingsAccessor(
  client: SupabaseClient,
  options: { ttlMs?: number } = {},
): SettingsAccessor {
  const ttl = options.ttlMs ?? CACHE_TTL_MS;
  const cache = new Map<string, { value: unknown; expiresAt: number }>();

  async function load(key: string): Promise<unknown> {
    const hit = cache.get(key);
    if (hit && hit.expiresAt > Date.now()) return hit.value;

    const { data, error } = await client
      .schema('core')
      .from('settings')
      .select('key, value')
      .eq('key', key)
      .maybeSingle();

    if (error) throw new Error(`Setting ${key} could not be read: ${error.message}`);
    if (!data) throw new Error(`Setting ${key} is not registered`);

    cache.set(key, { value: data.value, expiresAt: Date.now() + ttl });
    return data.value;
  }

  return {
    async get<T>(key: string) {
      return (await load(key)) as T;
    },
    async getInt(key: string) {
      return Number(await load(key));
    },
    async getNumber(key: string) {
      return Number(await load(key));
    },
    async getBool(key: string) {
      return Boolean(await load(key));
    },
    async getText(key: string) {
      const value = await load(key);
      return typeof value === 'string' ? value : String(value);
    },
    invalidate(key?: string) {
      if (key) cache.delete(key);
      else cache.clear();
    },
    async rows() {
      const { data, error } = await client
        .schema('core')
        .from('v_settings')
        .select('*')
        .order('key');
      if (error) throw new Error(`Settings could not be read: ${error.message}`);
      return (data ?? []) as SettingRow[];
    },
  };
}

/** Feature flags stay off until their Launch Gate passes (Arch Pack S12). */
export interface FeatureFlags {
  isOn(flag: string): boolean;
}

export function createFeatureFlags(flags: Record<string, boolean>): FeatureFlags {
  return { isOn: (flag) => flags[flag] === true };
}

/** The values group A ships, so code never repeats a literal (D18, D25, D79, D100, D108). */
export const SETTING_KEYS = {
  staffSessionHours: 'security.staff_session_hours',
  studentSessionHours: 'security.student_session_hours',
  stepUpWindowMinutes: 'security.step_up_window_minutes',
  trustedDeviceDays: 'security.trusted_device_days',
  emailCodeTtlMinutes: 'security.email_code_ttl_minutes',
  repeatedFactorResetReviewAfter: 'security.repeated_factor_reset_review_after',
  lockoutFailedAttempts: 'security.lockout_failed_attempts',
  resultAccessGraceDays: 'scope.result_access_grace_days',
  invigilatorAccessGraceDays: 'scope.invigilator_access_grace_days',
  scopeExpiryWarningDays: 'scope.expiry_warning_days',
  panelDecisionWorkingDays: 'governance.panel_decision_working_days',
  appealDecisionWorkingDays: 'governance.appeal_decision_working_days',
  actingAcademicDirectorLimitDays: 'governance.acting_academic_director_limit_days',
  capacityDecisionWorkingDays: 'governance.capacity_decision_working_days',
  scholarshipAwardThresholdNgn: 'governance.scholarship_award_threshold_ngn',
  onCallMinimumPeople: 'governance.on_call_minimum_people',
  auditMonthlyExtractDay: 'audit.monthly_extract_day',
} as const;

/** Which role owns each settings namespace, for the settings page. */
export const SETTING_OWNER_NAMESPACE: Record<string, RoleType> = {
  security: 'SystemAdmin',
  scope: 'AcademicDirector',
  governance: 'AcademicDirector',
  capacity: 'AcademicDirector',
  audit: 'FinanceOfficer',
};

/**
 * InnovaSci Open Academy Auth Client
 * Browser-side Supabase client with auth helpers
 */

import { createBrowserClient } from '@supabase/ssr';
import type { SupabaseClient, User, Session } from '@supabase/supabase-js';
import type {
  AuthState,
  AuthContextValue,
  RoleType,
  OrgUnitType,
  StepUpPurpose,
  Profile,
  RoleAssignment,
  StaffAccount,
} from '../types';

// ============================================================
// SINGLETON CLIENT
// ============================================================

let browserClient: SupabaseClient | null = null;

export function createClient(): SupabaseClient {
  if (browserClient) return browserClient;

  const supabaseUrl = process.env.NEXT_PUBLIC_SUPABASE_URL!;
  const supabasePublishableKey = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!;

  if (!supabaseUrl || !supabasePublishableKey) {
    throw new Error('Missing Supabase environment variables');
  }

  browserClient = createBrowserClient(supabaseUrl, supabasePublishableKey, {
    db: { schema: 'api' },
  });
  return browserClient;
}

export function getClient(): SupabaseClient {
  return browserClient || createClient();
}

// ============================================================
// AUTH HELPERS
// ============================================================

export async function getSession(): Promise<Session | null> {
  const supabase = getClient();
  const {
    data: { session },
  } = await supabase.auth.getSession();
  return session;
}

export async function getUser(): Promise<User | null> {
  const supabase = getClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  return user;
}

export async function getProfile(userId: string): Promise<Profile | null> {
  const supabase = getClient();
  const { data, error } = await supabase
    .from('my_profile')
    .select('*')
    .eq('user_id', userId)
    .single();

  if (error) return null;
  return data as Profile;
}

export async function getRoleAssignments(userId: string): Promise<RoleAssignment[]> {
  const supabase = getClient();
  const { data, error } = await supabase
    .from('my_role_assignments')
    .select('*')
    .eq('user_id', userId)
    .eq('status', 'active')
    .lte('scope_start_date', new Date().toISOString().split('T')[0])
    .or('scope_end_date.is.null,scope_end_date.gte.' + new Date().toISOString().split('T')[0]);

  if (error) return [];
  return data as RoleAssignment[];
}

export async function getStaffAccount(userId: string): Promise<StaffAccount | null> {
  const supabase = getClient();
  const { data, error } = await supabase
    .from('my_staff_account')
    .select('*')
    .eq('user_id', userId)
    .single();

  if (error) return null;
  return data as StaffAccount;
}

// ============================================================
// PERMISSION CHECKS (client-side, for UI only)
// ============================================================

/**
 * Check if user has a role (client-side approximation)
 * For actual authorization, always use core.has_role() RPC
 */
export function hasRole(
  roleAssignments: RoleAssignment[],
  role: RoleType,
  unitType?: OrgUnitType,
  unitId?: string
): boolean {
  return roleAssignments.some(ra => {
    if (ra.role_type !== role) return false;
    if (unitType && unitId) {
      // Platform roles match when no unit specified
      if (
        ra.org_unit_type === null &&
        ra.org_unit_id === null &&
        unitType === null &&
        unitId === null
      ) {
        return true;
      }
      // Note: Full org unit closure check requires server-side RPC
      return ra.org_unit_type === unitType && ra.org_unit_id === unitId;
    }
    return true;
  });
}

/**
 * Check if user is in scope for a unit (client-side approximation)
 */
export function inScope(
  roleAssignments: RoleAssignment[],
  unitType: OrgUnitType,
  unitId: string
): boolean {
  return roleAssignments.some(ra => {
    // Platform roles cover everything
    if (ra.org_unit_type === null && ra.org_unit_id === null) return true;
    // Note: Full org unit closure check requires server-side RPC
    return ra.org_unit_type === unitType && ra.org_unit_id === unitId;
  });
}

/**
 * Get current acting role for an action
 */
export function currentRoleFor(roleAssignments: RoleAssignment[], action: string): RoleType | null {
  // Priority order based on role hierarchy
  const priority: Record<RoleType, number> = {
    SuperAdmin: 1,
    SystemAdmin: 2,
    AcademicDirector: 3,
    FinanceOfficer: 4,
    Registrar: 5,
    ExaminationOfficer: 6,
    ProgrammeLead: 7,
    CurriculumQualityLead: 8,
    AdmissionOfficer: 9,
    CareerServicesOfficer: 10,
    AlumniCommsOfficer: 11,
    Support: 12,
    Instructor: 13,
    AssociateModerator: 14,
    MentorTA: 15,
    DataProtectionOfficer: 16,
  };

  const activeAssignments = roleAssignments
    .filter(ra => ra.status === 'active')
    .sort((a, b) => (priority[a.role_type] || 100) - (priority[b.role_type] || 100));

  return activeAssignments[0]?.role_type || null;
}

// ============================================================
// AUTH ACTIONS
// ============================================================

export async function signIn(email: string, password: string) {
  const supabase = getClient();
  return supabase.auth.signInWithPassword({ email, password });
}

export async function signUp(email: string, password: string, metadata?: Record<string, unknown>) {
  const supabase = getClient();
  return supabase.auth.signUp({ email, password, options: { data: metadata } });
}

export async function signOut() {
  const supabase = getClient();
  return supabase.auth.signOut();
}

export async function resetPassword(email: string) {
  const supabase = getClient();
  return supabase.auth.resetPasswordForEmail(email, {
    redirectTo: `${window.location.origin}/reset-password`,
  });
}

export async function updatePassword(password: string) {
  const supabase = getClient();
  return supabase.auth.updateUser({ password });
}

export async function refreshSession() {
  const supabase = getClient();
  return supabase.auth.refreshSession();
}

// ============================================================
// MFA HELPERS
// ============================================================

export async function enrollTOTP() {
  const supabase = getClient();
  return supabase.auth.mfa.enroll({ factorType: 'totp' });
}

export async function verifyTOTP(factorId: string, code: string) {
  const supabase = getClient();
  // @ts-expect-error - Supabase types require challengeId for phone but TOTP uses factorId+code
  return supabase.auth.mfa.verify({ factorId, code } as {
    factorId: string;
    code: string;
    challengeId?: never;
  });
}

export async function enrollWebAuthn() {
  const supabase = getClient();
  return supabase.auth.mfa.enroll({ factorType: 'webauthn' });
}

export async function listFactors() {
  const supabase = getClient();
  return supabase.auth.mfa.listFactors();
}

export async function unenrollFactor(factorId: string) {
  const supabase = getClient();
  return supabase.auth.mfa.unenroll({ factorId });
}

// ============================================================
// STEP-UP HELPERS
// ============================================================

export async function issueStepUp(
  purpose: StepUpPurpose
): Promise<{ data: { challenge_id: string; expires_at: string } | null; error: Error | null }> {
  const supabase = getClient();
  return supabase.functions.invoke('stepup-issue', { body: { purpose } });
}

export async function verifyStepUp(
  challengeId: string,
  code: string
): Promise<{ data: { grant_id: string; expires_at: string } | null; error: Error | null }> {
  const supabase = getClient();
  return supabase.functions.invoke('stepup-verify', { body: { challenge_id: challengeId, code } });
}

// ============================================================
// ADMIN HELPERS (require SuperAdmin role)
// ============================================================

export async function createStaffAccount(data: {
  email: string;
  legal_name: string;
  display_name?: string;
  role_type: RoleType;
  org_unit_type?: OrgUnitType;
  org_unit_id?: string;
  scope_start_date?: string;
  scope_end_date?: string;
}): Promise<{ data: { user_id: string; message: string } | null; error: Error | null }> {
  const supabase = getClient();
  return supabase.functions.invoke('admin-create-staff', { body: data });
}

export async function revokeRole(
  assignmentId: string,
  reason: string
): Promise<{ data: { message: string } | null; error: Error | null }> {
  const supabase = getClient();
  return supabase.functions.invoke('admin-revoke-role', {
    body: { assignment_id: assignmentId, reason },
  });
}

export async function resetFactor(
  userId: string,
  approver1Id: string,
  approver2Id: string
): Promise<{ data: { request_id: string } | null; error: Error | null }> {
  const supabase = getClient();
  return supabase.functions.invoke('admin-reset-factor', {
    body: { user_id: userId, approver_1_id: approver1Id, approver_2_id: approver2Id },
  });
}

// ============================================================
// AUTH STATE SUBSCRIPTION
// ============================================================

export function onAuthStateChange(callback: (event: string, session: Session | null) => void) {
  const supabase = getClient();
  return supabase.auth.onAuthStateChange(callback);
}

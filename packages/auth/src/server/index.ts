/**
 * InnovaSci Open Academy Auth Server
 * Server-side Supabase client with auth helpers
 * For use in Next.js server components, API routes, and middleware
 */

import { createServerClient, type CookieOptions } from '@supabase/ssr';
import { cookies } from 'next/headers';
import type { SupabaseClient, User, Session } from '@supabase/supabase-js';
import type {
  Profile,
  RoleAssignment,
  StaffAccount,
  RoleType,
  OrgUnitType,
  StepUpPurpose,
} from '../types';

// ============================================================
// SERVER CLIENT
// ============================================================

export function createServerSupabaseClient(): SupabaseClient {
  const cookieStore = cookies();

  return createServerClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!,
    {
      db: { schema: 'api' },
      cookies: {
        get(name: string) {
          return cookieStore.get(name)?.value;
        },
        set(name: string, value: string, options: CookieOptions) {
          try {
            cookieStore.set({ name, value, ...options });
          } catch {
            // Ignore cookie errors in server components
          }
        },
        remove(name: string, options: CookieOptions) {
          try {
            cookieStore.set({ name, value: '', ...options });
          } catch {
            // Ignore cookie errors in server components
          }
        },
      },
    }
  );
}

// ============================================================
// SERVICE ROLE CLIENT (for admin operations)
// ============================================================

let serviceClient: SupabaseClient | null = null;

export function getServiceClient(): SupabaseClient {
  if (serviceClient) return serviceClient;

  serviceClient = createServerClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.SUPABASE_SECRET_KEY!,
    {
      db: { schema: 'api' },
      auth: { persistSession: false },
      cookies: {
        get() {
          return undefined;
        },
        set() {},
        remove() {},
      },
    }
  );

  return serviceClient;
}

// ============================================================
// AUTH HELPERS
// ============================================================

export async function getServerSession(): Promise<Session | null> {
  const supabase = createServerSupabaseClient();
  const {
    data: { session },
  } = await supabase.auth.getSession();
  return session;
}

export async function getServerUser(): Promise<User | null> {
  const supabase = createServerSupabaseClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  return user;
}

export async function getServerProfile(userId: string): Promise<Profile | null> {
  const supabase = createServerSupabaseClient();
  const { data, error } = await supabase
    .from('my_profile')
    .select('*')
    .eq('user_id', userId)
    .single();

  if (error) return null;
  return data as Profile;
}

export async function getServerRoleAssignments(userId: string): Promise<RoleAssignment[]> {
  const supabase = createServerSupabaseClient();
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

export async function getServerStaffAccount(userId: string): Promise<StaffAccount | null> {
  const supabase = createServerSupabaseClient();
  const { data, error } = await supabase
    .from('my_staff_account')
    .select('*')
    .eq('user_id', userId)
    .single();

  if (error) return null;
  return data as StaffAccount;
}

// ============================================================
// PERMISSION CHECKS (server-side, uses RPC)
// ============================================================

/**
 * Check if user has a role (server-side, uses core.has_role RPC)
 */
export async function checkHasRole(
  role: RoleType,
  unitType?: OrgUnitType,
  unitId?: string
): Promise<boolean> {
  const supabase = createServerSupabaseClient();
  const { data, error } = await supabase.rpc('core.has_role', {
    p_role: role,
    p_unit_type: unitType,
    p_unit_id: unitId,
  });

  if (error) return false;
  return data as boolean;
}

/**
 * Check if user is in scope for a unit (server-side, uses core.in_scope RPC)
 */
export async function checkInScope(unitType: OrgUnitType, unitId: string): Promise<boolean> {
  const supabase = createServerSupabaseClient();
  const { data, error } = await supabase.rpc('core.in_scope', {
    p_unit_type: unitType,
    p_unit_id: unitId,
  });

  if (error) return false;
  return data as boolean;
}

/**
 * Check if user is panel member (server-side, uses core.is_panel_member RPC)
 */
export async function checkIsPanelMember(panelId: string): Promise<boolean> {
  const supabase = createServerSupabaseClient();
  const { data, error } = await supabase.rpc('core.is_panel_member', { p_panel: panelId });

  if (error) return false;
  return data as boolean;
}

/**
 * Check if user is recused (server-side, uses core.is_recused RPC)
 */
export async function checkIsRecused(userId: string, caseRef: string): Promise<boolean> {
  const supabase = createServerSupabaseClient();
  const { data, error } = await supabase.rpc('core.is_recused', {
    p_user_id: userId,
    p_case_ref: caseRef,
  });

  if (error) return false;
  return data as boolean;
}

/**
 * Get current acting role for action (server-side, uses core.current_role_for RPC)
 */
export async function getCurrentRoleFor(action: string): Promise<RoleType | null> {
  const supabase = createServerSupabaseClient();
  const { data, error } = await supabase.rpc('core.current_role_for', { p_action: action });

  if (error) return null;
  return data as RoleType | null;
}

/**
 * Check if step-up is required (server-side, uses core.require_step_up RPC)
 */
export async function checkRequireStepUp(purpose: StepUpPurpose): Promise<boolean> {
  const supabase = createServerSupabaseClient();
  const { data, error } = await supabase.rpc('core.require_step_up', { p_purpose: purpose });

  if (error) return false;
  return data as boolean;
}

// ============================================================
// ADMIN OPERATIONS (service role)
// ============================================================

export async function adminCreateStaffAccount(data: {
  email: string;
  legal_name: string;
  display_name?: string;
  role_type: RoleType;
  org_unit_type?: OrgUnitType;
  org_unit_id?: string;
  scope_start_date?: string;
  scope_end_date?: string;
}) {
  const supabase = createServerSupabaseClient();
  return supabase.rpc('create_staff_account', {
    p_email: data.email,
    p_legal_name: data.legal_name,
    p_display_name: data.display_name || data.legal_name,
    p_role_type: data.role_type,
    p_org_unit_type: data.org_unit_type,
    p_org_unit_id: data.org_unit_id,
    p_scope_start_date: data.scope_start_date || new Date().toISOString().split('T')[0],
    p_scope_end_date: data.scope_end_date,
  });
}

export async function adminRevokeRole(assignmentId: string, reason: string) {
  const supabase = createServerSupabaseClient();
  return supabase.rpc('revoke_role', {
    p_assignment_id: assignmentId,
    p_reason: reason,
  });
}

// ============================================================
// SETTINGS (server-side)
// ============================================================

export async function getSetting(key: string, scopeType?: OrgUnitType, scopeId?: string) {
  const supabase = createServerSupabaseClient();
  return supabase.rpc('platform.settings_get', {
    p_key: key,
    p_scope_type: scopeType,
    p_scope_id: scopeId,
  });
}

export async function setSetting(
  key: string,
  value: unknown,
  scopeType?: OrgUnitType,
  scopeId?: string,
  reason?: string
) {
  const supabase = createServerSupabaseClient();
  return supabase.rpc('platform.settings_set', {
    p_key: key,
    p_value: value,
    p_scope_type: scopeType,
    p_scope_id: scopeId,
    p_reason: reason,
  });
}

// ============================================================
// AUDIT LOGGING (server-side)
// ============================================================

export async function audit(
  action: string,
  objectType: string,
  objectId: string | null,
  before: Record<string, unknown> | null,
  after: Record<string, unknown> | null,
  ip?: string,
  requestId?: string
) {
  const supabase = getServiceClient();
  return supabase.rpc('core.audit', {
    p_action: action,
    p_object_type: objectType,
    p_object_id: objectId,
    p_before: before,
    p_after: after,
    p_ip: ip,
    p_request_id: requestId,
  });
}

// ============================================================
// MIDDLEWARE HELPER
// ============================================================

export async function updateSession(request: Request) {
  const supabase = createServerSupabaseClient();
  const response = new Response(null, { status: 200 });

  // Refresh session if needed
  const {
    data: { session },
  } = await supabase.auth.getSession();

  if (session) {
    // Session exists, refresh if needed
    const { error } = await supabase.auth.refreshSession();
    if (error) {
      console.error('Session refresh failed:', error);
    }
  }

  return response;
}

// ============================================================
// ROUTE PROTECTION
// ============================================================

export interface ProtectedRouteOptions {
  requiredRole?: RoleType;
  requiredScope?: { type: OrgUnitType; id: string };
  redirectTo?: string;
}

export async function protectRoute(options: ProtectedRouteOptions = {}) {
  const { requiredRole, requiredScope, redirectTo = '/login' } = options;

  const session = await getServerSession();
  if (!session) {
    return {
      allowed: false,
      redirect: `${redirectTo}?redirect=${encodeURIComponent(window.location.pathname)}`,
    };
  }

  if (requiredRole) {
    const hasRole = await checkHasRole(requiredRole, requiredScope?.type, requiredScope?.id);
    if (!hasRole) {
      return { allowed: false, redirect: '/unauthorized' };
    }
  }

  if (requiredScope) {
    const inScope = await checkInScope(requiredScope.type, requiredScope.id);
    if (!inScope) {
      return { allowed: false, redirect: '/unauthorized' };
    }
  }

  return { allowed: true, session };
}

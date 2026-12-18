/**
 * InnovaSci Open Academy Auth Hooks
 * React hooks for authentication and authorization
 */

'use client';

import { createContext, useContext, useEffect, useState, useCallback, ReactNode } from 'react';
import { createBrowserClient } from '@supabase/ssr';
import type { SupabaseClient, User, Session } from '@supabase/supabase-js';
import type {
  AuthState,
  AuthContextValue,
  Profile,
  RoleAssignment,
  StaffAccount,
  RoleType,
  OrgUnitType,
  StepUpPurpose,
} from '../types';

// ============================================================
// AUTH CONTEXT
// ============================================================

const AuthContext = createContext<AuthContextValue | null>(null);

export function AuthProvider({ children }: { children: ReactNode }) {
  const [state, setState] = useState<AuthState>({
    user: null,
    session: null,
    profile: null,
    roleAssignments: [],
    staffAccount: null,
    loading: true,
    error: null,
  });

  const supabase = createBrowserClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!,
    { db: { schema: 'api' } }
  );

  // Fetch profile and role assignments
  const fetchUserData = useCallback(
    async (userId: string) => {
      try {
        const [profileRes, rolesRes, staffRes] = await Promise.all([
          supabase.from('my_profile').select('*').eq('user_id', userId).single(),
          supabase
            .from('my_role_assignments')
            .select('*')
            .eq('user_id', userId)
            .eq('status', 'active')
            .lte('scope_start_date', new Date().toISOString().split('T')[0])
            .or(
              'scope_end_date.is.null,scope_end_date.gte.' + new Date().toISOString().split('T')[0]
            ),
          supabase.from('my_staff_account').select('*').eq('user_id', userId).single(),
        ]);

        setState(prev => ({
          ...prev,
          profile: profileRes.data as Profile | null,
          roleAssignments: rolesRes.data as RoleAssignment[] | [],
          staffAccount: staffRes.data as StaffAccount | null,
        }));
      } catch (error) {
        console.error('Failed to fetch user data:', error);
      }
    },
    [supabase]
  );

  // Initialize auth state
  useEffect(() => {
    let mounted = true;

    const initAuth = async () => {
      const {
        data: { session },
      } = await supabase.auth.getSession();

      if (mounted) {
        setState(prev => ({
          ...prev,
          session,
          user: session?.user ?? null,
          loading: false,
        }));

        if (session?.user) {
          await fetchUserData(session.user.id);
        }
      }
    };

    initAuth();

    const {
      data: { subscription },
    } = supabase.auth.onAuthStateChange(async (event, session) => {
      if (!mounted) return;

      setState(prev => ({
        ...prev,
        session,
        user: session?.user ?? null,
        loading: false,
      }));

      if (session?.user) {
        await fetchUserData(session.user.id);
      } else {
        setState(prev => ({
          ...prev,
          profile: null,
          roleAssignments: [],
          staffAccount: null,
        }));
      }
    });

    return () => {
      mounted = false;
      subscription.unsubscribe();
    };
  }, [supabase, fetchUserData]);

  // Auth actions
  const signIn = useCallback(
    async (email: string, password: string) => {
      const { error } = await supabase.auth.signInWithPassword({ email, password });
      return { error };
    },
    [supabase]
  );

  const signUp = useCallback(
    async (email: string, password: string, metadata?: Record<string, unknown>) => {
      const { error } = await supabase.auth.signUp({
        email,
        password,
        options: { data: metadata },
      });
      return { error };
    },
    [supabase]
  );

  const signOut = useCallback(async () => {
    await supabase.auth.signOut();
  }, [supabase]);

  const resetPassword = useCallback(
    async (email: string) => {
      const { error } = await supabase.auth.resetPasswordForEmail(email, {
        redirectTo: `${window.location.origin}/reset-password`,
      });
      return { error };
    },
    [supabase]
  );

  const updatePassword = useCallback(
    async (password: string) => {
      const { error } = await supabase.auth.updateUser({ password });
      return { error };
    },
    [supabase]
  );

  const refreshSession = useCallback(async () => {
    await supabase.auth.refreshSession();
  }, [supabase]);

  // Permission checks (client-side approximations)
  const hasRole = useCallback(
    (role: RoleType, unitType?: OrgUnitType, unitId?: string) => {
      return state.roleAssignments.some(ra => {
        if (ra.role_type !== role) return false;
        if (unitType && unitId) {
          if (ra.org_unit_type === null && ra.org_unit_id === null) return true;
          return ra.org_unit_type === unitType && ra.org_unit_id === unitId;
        }
        return true;
      });
    },
    [state.roleAssignments]
  );

  const inScope = useCallback(
    (unitType: OrgUnitType, unitId: string) => {
      return state.roleAssignments.some(ra => {
        if (ra.org_unit_type === null && ra.org_unit_id === null) return true;
        return ra.org_unit_type === unitType && ra.org_unit_id === unitId;
      });
    },
    [state.roleAssignments]
  );

  const isPanelMember = useCallback((panelId: string) => {
    // This would need an RPC call for accurate results
    // For now, return false and use server-side check
    return false;
  }, []);

  const isRecused = useCallback((userId: string, caseRef: string) => {
    // This would need an RPC call for accurate results
    return false;
  }, []);

  const currentRoleFor = useCallback(
    (action: string): RoleType | null => {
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

      const activeAssignments = state.roleAssignments
        .filter(ra => ra.status === 'active')
        .sort((a, b) => (priority[a.role_type] || 100) - (priority[b.role_type] || 100));

      return activeAssignments[0]?.role_type || null;
    },
    [state.roleAssignments]
  );

  const requireStepUp = useCallback(
    (purpose: StepUpPurpose) => {
      // Client-side check - for actual enforcement use server-side RPC
      const session = state.session;
      if (!session) return false;

      const aal = (session as { aal?: string }).aal || 'aal1';
      if (aal === 'aal2') return true;

      // Check for step-up grant (would need RPC)
      return false;
    },
    [state.session]
  );

  const value: AuthContextValue = {
    ...state,
    signIn,
    signUp,
    signOut,
    resetPassword,
    updatePassword,
    refreshSession,
    hasRole,
    inScope,
    isPanelMember,
    isRecused,
    currentRoleFor,
    requireStepUp,
  };

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

export function useAuth(): AuthContextValue {
  const context = useContext(AuthContext);
  if (!context) {
    throw new Error('useAuth must be used within an AuthProvider');
  }
  return context;
}

// ============================================================
// PERMISSION HOOKS
// ============================================================

export function useHasRole(role: RoleType, unitType?: OrgUnitType, unitId?: string): boolean {
  const { hasRole } = useAuth();
  return hasRole(role, unitType, unitId);
}

export function useInScope(unitType: OrgUnitType, unitId: string): boolean {
  const { inScope } = useAuth();
  return inScope(unitType, unitId);
}

export function useCurrentRoleFor(action: string): RoleType | null {
  const { currentRoleFor } = useAuth();
  return currentRoleFor(action);
}

export function useRequireStepUp(purpose: StepUpPurpose): boolean {
  const { requireStepUp } = useAuth();
  return requireStepUp(purpose);
}

export function useIsStaff(): boolean {
  const { staffAccount } = useAuth();
  return !!staffAccount && staffAccount.status === 'active';
}

export function useIsSuperAdmin(): boolean {
  const { hasRole } = useAuth();
  return hasRole('SuperAdmin');
}

export function useIsSystemAdmin(): boolean {
  const { hasRole } = useAuth();
  return hasRole('SystemAdmin');
}

export function useIsAcademicDirector(): boolean {
  const { hasRole } = useAuth();
  return hasRole('AcademicDirector');
}

export function useIsProgrammeLead(unitType?: OrgUnitType, unitId?: string): boolean {
  const { hasRole } = useAuth();
  return hasRole('ProgrammeLead', unitType, unitId);
}

export function useIsInstructor(unitType?: OrgUnitType, unitId?: string): boolean {
  const { hasRole } = useAuth();
  return hasRole('Instructor', unitType, unitId);
}

export function useIsFinanceOfficer(): boolean {
  const { hasRole } = useAuth();
  return hasRole('FinanceOfficer');
}

export function useIsRegistrar(): boolean {
  const { hasRole } = useAuth();
  return hasRole('Registrar');
}

export function useIsExaminationOfficer(): boolean {
  const { hasRole } = useAuth();
  return hasRole('ExaminationOfficer');
}

export function useIsAdmissionOfficer(): boolean {
  const { hasRole } = useAuth();
  return hasRole('AdmissionOfficer');
}

export function useIsSupport(): boolean {
  const { hasRole } = useAuth();
  return hasRole('Support');
}

export function useIsDPO(): boolean {
  const { hasRole } = useAuth();
  return hasRole('DataProtectionOfficer');
}

// ============================================================
// MFA HOOKS
// ============================================================

export function useMFA() {
  const supabase = createBrowserClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!,
    { db: { schema: 'api' } }
  );

  const enrollTOTP = useCallback(async () => {
    return supabase.auth.mfa.enroll({ factorType: 'totp' });
  }, [supabase]);

  const verifyTOTP = useCallback(
    async (factorId: string, code: string) => {
      // @ts-expect-error - Supabase types require challengeId for phone but TOTP uses factorId+code
      return supabase.auth.mfa.verify({ factorId, code } as {
        factorId: string;
        code: string;
        challengeId?: never;
      });
    },
    [supabase]
  );

  const enrollWebAuthn = useCallback(async () => {
    return supabase.auth.mfa.enroll({ factorType: 'webauthn' });
  }, [supabase]);

  const listFactors = useCallback(async () => {
    return supabase.auth.mfa.listFactors();
  }, [supabase]);

  const unenrollFactor = useCallback(
    async (factorId: string) => {
      return supabase.auth.mfa.unenroll({ factorId });
    },
    [supabase]
  );

  return { enrollTOTP, verifyTOTP, enrollWebAuthn, listFactors, unenrollFactor };
}

// ============================================================
// STEP-UP HOOKS
// ============================================================

export function useStepUp(): {
  issueChallenge: (
    purpose: StepUpPurpose
  ) => Promise<{ data: { challenge_id: string; expires_at: string } | null; error: Error | null }>;
  verifyChallenge: (
    challengeId: string,
    code: string
  ) => Promise<{ data: { grant_id: string; expires_at: string } | null; error: Error | null }>;
} {
  const supabase = createBrowserClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!,
    { db: { schema: 'api' } }
  );

  const issueChallenge = useCallback(
    async (purpose: StepUpPurpose) => {
      return supabase.functions.invoke('stepup-issue', { body: { purpose } });
    },
    [supabase]
  );

  const verifyChallenge = useCallback(
    async (challengeId: string, code: string) => {
      return supabase.functions.invoke('stepup-verify', {
        body: { challenge_id: challengeId, code },
      });
    },
    [supabase]
  );

  return { issueChallenge, verifyChallenge };
}

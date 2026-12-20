import { cookies } from 'next/headers';
import { redirect } from 'next/navigation';
import { createServerClient, type CookieOptions } from '@supabase/ssr';
import type { SupabaseClient, User } from '@supabase/supabase-js';
import type { RoleType } from '@innovasci/schema-types';

export interface RoleInForce {
  role_type: RoleType;
  org_unit_type: string;
  org_unit_id: string;
  org_unit_name: string;
  status: string;
  scope_end_date: string | null;
}

/** Server client bound to the request cookies. */
export function createServerSupabase(): SupabaseClient {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !anonKey) {
    throw new Error('NEXT_PUBLIC_SUPABASE_URL and NEXT_PUBLIC_SUPABASE_ANON_KEY are required');
  }

  const cookieStore = cookies();

  return createServerClient(url, anonKey, {
    cookies: {
      getAll() {
        return cookieStore.getAll();
      },
      setAll(cookiesToSet: { name: string; value: string; options: CookieOptions }[]) {
        try {
          for (const { name, value, options } of cookiesToSet) {
            cookieStore.set(name, value, options);
          }
        } catch {
          // Called from a Server Component: the middleware refreshes the session instead.
        }
      },
    },
  });
}

export async function getCurrentUser(client: SupabaseClient): Promise<User | null> {
  const { data } = await client.auth.getUser();
  return data.user ?? null;
}

export async function getRolesInForce(client: SupabaseClient): Promise<RoleInForce[]> {
  const { data, error } = await client.schema('core').rpc('current_roles');
  if (error) return [];
  return (data ?? []) as RoleInForce[];
}

export function holdsRole(roles: RoleInForce[], role: RoleType): boolean {
  return roles.some((r) => r.role_type === role);
}

export function holdsAnyRole(roles: RoleInForce[], allowed: readonly RoleType[]): boolean {
  return roles.some((r) => allowed.includes(r.role_type));
}

/**
 * Every staff page sits behind this: a signed-in person, a completed second factor,
 * and at least one staff role (D18).
 */
export async function requireStaffSession(allowed?: readonly RoleType[]) {
  const client = createServerSupabase();
  const user = await getCurrentUser(client);

  if (!user) redirect('/sign-in');

  const { data: assurance } = await client.auth.mfa.getAuthenticatorAssuranceLevel();
  if (assurance?.currentLevel !== 'aal2') redirect('/sign-in/mfa');

  const { data: profile } = await client
    .schema('core')
    .from('profiles')
    .select('user_id, display_name, email, account_kind, status')
    .eq('user_id', user.id)
    .maybeSingle();

  if (!profile || profile.account_kind !== 'staff') {
    redirect('/no-access');
  }
  if (profile.status === 'invited') redirect('/enrol-factor');
  if (profile.status !== 'active') redirect('/no-access');

  const roles = await getRolesInForce(client);
  if (roles.length === 0) redirect('/no-access');
  if (allowed && !holdsAnyRole(roles, allowed)) redirect('/no-access');

  return { client, user, profile, roles };
}

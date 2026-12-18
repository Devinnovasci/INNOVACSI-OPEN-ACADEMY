/**
 * Custom Access Token Hook
 * Adds mfa_verified and staff claims to the JWT
 * Called by Supabase Auth on every token refresh
 */
import { createClient } from 'npm:@supabase/supabase-js@2';

interface AuthHookPayload {
  user_id: string;
  session_id: string;
  claims: Record<string, unknown>;
}

interface StaffAccountRow {
  user_id: string;
  status: string;
  mfa_enrolled_at: string | null;
  webauthn_enrolled_at: string | null;
}

Deno.serve(async (req: Request): Promise<Response> => {
  try {
    const payload: AuthHookPayload = await req.json();

    const { user_id, claims } = payload;

    // Create Supabase client with service role
    const supabase = createClient(
      Deno.env.get('SUPABASE_URL')!,
      Deno.env.get('SUPABASE_SECRET_KEY')!,
      { auth: { persistSession: false }, db: { schema: 'api' } }
    );

    // Fetch staff account info through the api service read model; core is not exposed to PostgREST.
    const { data: staffAccount, error } = await supabase
      .from('staff_account_by_user')
      .select('user_id, status, mfa_enrolled_at, webauthn_enrolled_at')
      .eq('user_id', user_id)
      .single();

    if (error && error.code !== 'PGRST116') {
      // PGRST116 = no rows
      console.error('Error fetching staff account:', error);
      return new Response(JSON.stringify({ error: 'Internal error' }), { status: 500 });
    }

    const isStaff = !!staffAccount && staffAccount.status === 'active';
    const mfaVerified = isStaff && !!staffAccount.mfa_enrolled_at;

    // Determine AAL from existing claims
    const aal = (claims.aal as string) || 'aal1';
    const amr = (claims.amr as string[]) || [];

    // For D18 roles, check if WebAuthn is enrolled
    // This is informational; the actual enforcement is in has_role()
    const hasWebAuthn = !!staffAccount?.webauthn_enrolled_at;

    // Return modified claims
    return new Response(
      JSON.stringify({
        claims: {
          ...claims,
          mfa_verified: mfaVerified,
          staff: isStaff,
          // Keep original AAL and AMR
          aal,
          amr,
        },
      }),
      {
        headers: { 'Content-Type': 'application/json' },
        status: 200,
      }
    );
  } catch (err) {
    console.error('Auth hook error:', err);
    return new Response(JSON.stringify({ error: 'Internal error' }), { status: 500 });
  }
});

/**
 * Shared JWT verification for Edge Functions
 */
import { createClient } from 'npm:@supabase/supabase-js@2';

export interface AuthResult {
  valid: boolean;
  user_id?: string;
  claims?: Record<string, unknown>;
  error?: string;
  status?: number;
}

export async function verifyJWT(req: Request, requiredRoles: string[] = []): Promise<AuthResult> {
  const authHeader = req.headers.get('Authorization');
  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    return { valid: false, error: 'Missing or invalid Authorization header', status: 401 };
  }

  const token = authHeader.slice(7);

  const supabase = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_SECRET_KEY')!,
    { auth: { persistSession: false }, db: { schema: 'api' } }
  );

  // Verify the JWT using Supabase's getClaims equivalent
  // We use the auth admin API to verify
  const {
    data: { user },
    error,
  } = await supabase.auth.admin.getUserById(
    // We need to extract user_id from token first
    // For now, use getUser with the token
    ''
  );

  // Better approach: verify JWT locally using the JWT secret
  // But Supabase doesn't expose the secret to Edge Functions easily
  // Instead, we call the auth API with the token
  const { data: userData, error: userError } = await supabase.auth.getUser(token);

  if (userError || !userData.user) {
    return { valid: false, error: 'Invalid or expired token', status: 401 };
  }

  const user = userData.user;
  const claims = user.app_metadata || {};

  // Check required roles
  if (requiredRoles.length > 0) {
    // Query role_assignments for active roles
    const { data: roles, error: rolesError } = await supabase
      .from('role_assignments_by_user')
      .select('role_type')
      .eq('user_id', user.id)
      .eq('status', 'active')
      .lte('scope_start_date', new Date().toISOString().split('T')[0])
      .or('scope_end_date.is.null,scope_end_date.gte.' + new Date().toISOString().split('T')[0]);

    if (rolesError) {
      console.error('Role check error:', rolesError);
      return { valid: false, error: 'Role verification failed', status: 500 };
    }

    const userRoles = roles?.map(r => r.role_type) || [];
    const hasRequiredRole = requiredRoles.some(r => userRoles.includes(r));

    if (!hasRequiredRole) {
      return { valid: false, error: 'Insufficient permissions', status: 403 };
    }
  }

  return { valid: true, user_id: user.id, claims };
}

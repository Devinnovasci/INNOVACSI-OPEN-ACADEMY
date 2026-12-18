/**
 * admin-revoke-role Edge Function
 * Revokes a role assignment
 * Only callable by verified SuperAdmin session
 */
import { createClient } from 'npm:@supabase/supabase-js@2';
import { verifyJWT } from '../_shared/auth.ts';

interface RevokeRoleRequest {
  assignment_id: string;
  reason: string;
}

Deno.serve(async (req: Request): Promise<Response> => {
  const authResult = await verifyJWT(req, ['SuperAdmin']);
  if (!authResult.valid) {
    return new Response(JSON.stringify({ error: authResult.error }), { status: authResult.status });
  }

  try {
    const body: RevokeRoleRequest = await req.json();

    if (!body.assignment_id || !body.reason) {
      return new Response(JSON.stringify({ error: 'assignment_id and reason are required' }), {
        status: 400,
      });
    }

    const authHeader = req.headers.get('Authorization');
    if (!authHeader) {
      return new Response(JSON.stringify({ error: 'Missing Authorization header' }), {
        status: 401,
      });
    }

    const supabase = createClient(
      Deno.env.get('SUPABASE_URL')!,
      Deno.env.get('SUPABASE_SECRET_KEY')!,
      {
        auth: { persistSession: false },
        db: { schema: 'api' },
        global: { headers: { Authorization: authHeader } },
      }
    );

    const { error } = await supabase.rpc('revoke_role', {
      p_assignment_id: body.assignment_id,
      p_reason: body.reason,
    });

    if (error) {
      console.error('Database error:', error);
      return new Response(JSON.stringify({ error: error.message }), { status: 500 });
    }

    return new Response(JSON.stringify({ message: 'Role revoked successfully' }), {
      status: 200,
      headers: { 'Content-Type': 'application/json' },
    });
  } catch (err) {
    console.error('Function error:', err);
    return new Response(JSON.stringify({ error: 'Internal error' }), { status: 500 });
  }
});

// Creates a staff account and its first role. This function is the only component that holds
// the service role key, so the staff app never needs it (Architecture Pack S3).
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.0';

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function reply(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, 'Content-Type': 'application/json' },
  });
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (request.method !== 'POST') return reply(405, { error: 'Method not allowed' });

  const url = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !anonKey || !serviceKey) return reply(500, { error: 'Function is not configured' });

  const authorization = request.headers.get('Authorization');
  if (!authorization) return reply(401, { error: 'Sign in first' });

  const caller = createClient(url, anonKey, { global: { headers: { Authorization: authorization } } });
  const { data: auth, error: authError } = await caller.auth.getUser();
  if (authError || !auth.user) return reply(401, { error: 'Sign in first' });

  const { data: isSuperAdmin } = await caller
    .schema('core')
    .rpc('has_role', { p_role_type: 'SuperAdmin', p_user: auth.user.id });
  if (isSuperAdmin !== true) return reply(403, { error: 'Only the Super Admin invites staff' });

  const body = await request.json().catch(() => null);
  if (!body || typeof body.email !== 'string' || typeof body.displayName !== 'string') {
    return reply(400, { error: 'email and displayName are required' });
  }
  if (!body.roleType || !body.orgUnitType || !body.orgUnitId) {
    return reply(400, { error: 'roleType, orgUnitType and orgUnitId are required' });
  }

  const admin = createClient(url, serviceKey, { auth: { persistSession: false } });

  const { data: link, error: linkError } = await admin.auth.admin.generateLink({
    type: 'invite',
    email: body.email,
    options: { data: { display_name: body.displayName } },
  });
  if (linkError || !link.user) return reply(400, { error: linkError?.message ?? 'Invitation failed' });

  const { error: profileError } = await admin.schema('core').from('profiles').insert({
    user_id: link.user.id,
    account_kind: 'staff',
    display_name: body.displayName,
    email: body.email,
    phone: body.phone || null,
    time_zone: body.timeZone || 'Africa/Lagos',
    status: 'invited',
  });
  if (profileError) {
    await admin.auth.admin.deleteUser(link.user.id);
    return reply(400, { error: profileError.message });
  }

  const { error: roleError } = await admin.schema('core').rpc('assign_role', {
    p_user_id: link.user.id,
    p_role_type: body.roleType,
    p_org_unit_type: body.orgUnitType,
    p_org_unit_id: body.orgUnitId,
    p_scope_end_date: body.scopeEndDate || null,
    p_reason: body.reason || 'Staff invitation',
  });
  if (roleError) return reply(400, { error: roleError.message });

  return reply(200, {
    user_id: link.user.id,
    invite_link: link.properties?.action_link ?? null,
    note: 'The account stays invited until the person enrols a verified second factor.',
  });
});

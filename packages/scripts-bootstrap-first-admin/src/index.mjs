#!/usr/bin/env node
/**
 * Creates the first Super Admin, and only the first (D90 control 5).
 *
 * Run once, from a trusted machine, with the service role key in the environment:
 *   SUPABASE_URL=... SUPABASE_SERVICE_ROLE_KEY=... BOOTSTRAP_EMAIL=... pnpm bootstrap:first-admin
 *
 * It refuses to run when any Super Admin assignment already exists, so it cannot be used to
 * create a second one. Nothing is written to disk: the invite link is printed once.
 */

const url = (process.env.SUPABASE_URL ?? process.env.NEXT_PUBLIC_SUPABASE_URL ?? '').replace(/\/$/, '');
const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY ?? '';
const email = (process.env.BOOTSTRAP_EMAIL ?? '').trim().toLowerCase();
const displayName = (process.env.BOOTSTRAP_NAME ?? 'Founder').trim();

function fail(message) {
  console.error(`bootstrap: ${message}`);
  process.exit(1);
}

if (!url) fail('SUPABASE_URL is required');
if (!serviceKey) fail('SUPABASE_SERVICE_ROLE_KEY is required');
if (!email) fail('BOOTSTRAP_EMAIL is required');

const headers = {
  apikey: serviceKey,
  Authorization: `Bearer ${serviceKey}`,
  'Content-Type': 'application/json',
};

async function api(path, options = {}, profile) {
  const response = await fetch(`${url}${path}`, {
    ...options,
    headers: {
      ...headers,
      ...(profile ? { 'Accept-Profile': profile, 'Content-Profile': profile } : {}),
      ...(options.headers ?? {}),
    },
  });
  const text = await response.text();
  const body = text ? JSON.parse(text) : null;
  if (!response.ok) {
    throw new Error(`${path} failed (${response.status}): ${body?.message ?? text}`);
  }
  return body;
}

async function findUserByEmail(address) {
  const users = await api('/auth/v1/admin/users?page=1&per_page=200');
  const list = Array.isArray(users) ? users : (users?.users ?? []);
  return list.find((candidate) => (candidate.email ?? '').toLowerCase() === address) ?? null;
}

async function main() {
  const existing = await api(
    '/rest/v1/role_assignments?role_type=eq.SuperAdmin&status=in.(active,acting)&select=id,user_id',
    {},
    'core',
  );

  if (Array.isArray(existing) && existing.length > 0) {
    fail('a Super Admin already exists. This command only creates the first one.');
  }

  // Resumable: an interrupted earlier run may have created the account already.
  let user = await findUserByEmail(email);
  const created = !user;

  if (!user) {
    try {
      user = await api('/auth/v1/admin/users', {
        method: 'POST',
        body: JSON.stringify({
          email,
          email_confirm: true,
          user_metadata: { display_name: displayName, bootstrap: true },
        }),
      });
    } catch (error) {
      fail(`could not create the account: ${error.message}`);
    }
  }

  const userId = user.id;

  try {
    await api(
      '/rest/v1/profiles',
      {
        method: 'POST',
        body: JSON.stringify({
          user_id: userId,
          account_kind: 'staff',
          display_name: displayName,
          email,
          status: 'invited',
        }),
        headers: { Prefer: 'resolution=merge-duplicates,return=minimal' },
      },
      'core',
    );

    const academy = await api('/rest/v1/org_units?unit_type=eq.Academy&select=id&limit=1', {}, 'core');
    const academyId = Array.isArray(academy) && academy[0] ? academy[0].id : null;
    if (!academyId) throw new Error('the Academy root org unit is missing: run the migrations and the seed first');

    for (const role of ['SuperAdmin', 'SystemAdmin']) {
      await api(
        '/rest/v1/rpc/assign_role',
        {
          method: 'POST',
          body: JSON.stringify({
            p_user_id: userId,
            p_role_type: role,
            p_org_unit_type: 'Academy',
            p_org_unit_id: academyId,
            p_scope_end_date: null,
            p_reason: 'First administrator bootstrap',
          }),
        },
        'core',
      );
    }

    // A recovery link sets the password on an account that already exists, which is what
    // the bootstrap needs after creating the user.
    const link = await api('/auth/v1/admin/generate_link', {
      method: 'POST',
      body: JSON.stringify({ type: 'recovery', email }),
    });

    console.log('');
    console.log('First administrator created.');
    console.log(`  user id : ${userId}`);
    console.log(`  email   : ${email}`);
    console.log('  roles   : SuperAdmin, SystemAdmin (Academy scope)');
    console.log('');
    console.log('Set the password from this single-use link, then enrol a TOTP factor:');
    console.log(`  ${link?.action_link ?? '(no link returned)'}`);
    console.log('');
    console.log('The account stays invited, and cannot sign in, until a verified factor exists (D18).');
    console.log('The Super Admin cannot assign another Super Admin without the System Admin approving (D90).');
  } catch (error) {
    // Leave no half-built administrator behind: remove the account this run created.
    if (created) {
      await api(`/auth/v1/admin/users/${userId}`, { method: 'DELETE' }).catch(() => {});
    }
    fail(error.message);
  }
}

main().catch((error) => fail(error.message));

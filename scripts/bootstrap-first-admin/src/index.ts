#!/usr/bin/env node
/**
 * Bootstrap First Admin CLI
 * Creates the first SuperAdmin and SystemAdmin accounts
 * Run once on a trusted machine by the System Admin
 * Usage: pnpm bootstrap:first-admin --email <email> --name <name>
 */

import { program } from 'commander';
import { createClient } from '@supabase/supabase-js';
import * as crypto from 'crypto';
import * as readline from 'readline';
import * as dotenv from 'dotenv';

dotenv.config();

interface BootstrapOptions {
  email: string;
  name: string;
  supabaseUrl: string;
  serviceRoleKey: string;
  dryRun: boolean;
}

function generateRandomCredential(): string {
  // Generate a secure random credential: 4 words + 4 digits
  const words = [
    'alpha',
    'bravo',
    'charlie',
    'delta',
    'echo',
    'foxtrot',
    'golf',
    'hotel',
    'india',
    'juliet',
    'kilo',
    'lima',
    'mike',
    'november',
    'oscar',
    'papa',
    'quebec',
    'romeo',
    'sierra',
    'tango',
    'uniform',
    'victor',
    'whiskey',
    'xray',
    'yankee',
    'zulu',
  ];

  const selected = [];
  for (let i = 0; i < 4; i++) {
    const idx = crypto.randomInt(0, words.length);
    selected.push(words[idx]);
  }

  const digits = crypto.randomInt(1000, 10000).toString().padStart(4, '0');
  return `${selected.join('-')}-${digits}`;
}

async function checkExistingSuperAdmin(supabase: any): Promise<boolean> {
  const { data, error } = await supabase
    .from('core.role_assignments')
    .select('id')
    .eq('role_type', 'SuperAdmin')
    .eq('status', 'active')
    .limit(1);

  if (error) {
    throw new Error(`Failed to check existing SuperAdmin: ${error.message}`);
  }

  return (data?.length || 0) > 0;
}

async function createFirstAdmin(options: BootstrapOptions): Promise<void> {
  const { email, name, supabaseUrl, serviceRoleKey, dryRun } = options;

  console.log('🔐 InnovaSci Open Academy - Bootstrap First Admin');
  console.log('==================================================\n');

  // Validate email format
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    throw new Error('Invalid email format');
  }

  // Create Supabase client with service role
  const supabase = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false },
  });

  // Check if SuperAdmin already exists
  console.log('Checking for existing SuperAdmin...');
  const hasSuperAdmin = await checkExistingSuperAdmin(supabase);

  if (hasSuperAdmin) {
    console.error('❌ A SuperAdmin already exists. Bootstrap can only run once.');
    console.error('   If you need to reset, use the factor reset procedure.');
    process.exit(1);
  }

  console.log('✅ No existing SuperAdmin found. Proceeding...\n');

  // Generate single-use credential
  const credential = generateRandomCredential();
  const tempPassword = credential; // Use the credential as initial password

  console.log('📋 Generated single-use credential:');
  console.log(`   ${credential}`);
  console.log('');
  console.log('⚠️  IMPORTANT: Save this credential now. It will not be shown again.');
  console.log('   The user must sign in with this credential and immediately enrol MFA.\n');

  if (dryRun) {
    console.log('🔍 Dry run mode - no changes made');
    return;
  }

  // Confirm before proceeding
  const rl = readline.createInterface({
    input: process.stdin,
    output: process.stdout,
  });

  const confirmed = await new Promise<boolean>(resolve => {
    rl.question('Have you saved the credential? Type "yes" to continue: ', answer => {
      rl.close();
      resolve(answer.trim().toLowerCase() === 'yes');
    });
  });

  if (!confirmed) {
    console.log('❌ Aborted. Credential not saved.');
    process.exit(1);
  }

  console.log('\n👤 Creating SuperAdmin account...');

  // Create the auth user
  const { data: authData, error: authError } = await supabase.auth.admin.createUser({
    email,
    password: tempPassword,
    email_confirm: true,
    user_metadata: {
      legal_name: name,
      display_name: name,
      is_staff: true,
    },
  });

  if (authError || !authData.user) {
    throw new Error(`Failed to create auth user: ${authError?.message}`);
  }

  const userId = authData.user.id;
  console.log(`✅ Auth user created: ${userId}`);

  // Create staff_accounts row (pending until MFA enrolment)
  const { error: staffError } = await supabase.from('core.staff_accounts').insert({
    user_id: userId,
    status: 'pending',
    mfa_enrolled_at: null,
    webauthn_enrolled_at: null,
  });

  if (staffError) {
    throw new Error(`Failed to create staff account: ${staffError.message}`);
  }

  console.log('✅ Staff account created (pending MFA)');

  // Create SuperAdmin role assignment (platform role, no scope)
  const { error: saError } = await supabase.from('core.role_assignments').insert({
    user_id: userId,
    role_type: 'SuperAdmin',
    org_unit_type: null,
    org_unit_id: null,
    scope_start_date: new Date().toISOString().split('T')[0],
    scope_end_date: null,
    assigned_by: userId, // Self-assigned for bootstrap
    status: 'active',
  });

  if (saError) {
    throw new Error(`Failed to create SuperAdmin role: ${saError.message}`);
  }

  console.log('✅ SuperAdmin role assigned');

  // Create SystemAdmin role assignment
  const { error: sysError } = await supabase.from('core.role_assignments').insert({
    user_id: userId,
    role_type: 'SystemAdmin',
    org_unit_type: null,
    org_unit_id: null,
    scope_start_date: new Date().toISOString().split('T')[0],
    scope_end_date: null,
    assigned_by: userId,
    status: 'active',
  });

  if (sysError) {
    throw new Error(`Failed to create SystemAdmin role: ${sysError.message}`);
  }

  console.log('✅ SystemAdmin role assigned');

  // Audit the bootstrap
  const { error: auditError } = await supabase.rpc('core.audit', {
    p_action: 'BOOTSTRAP_FIRST_ADMIN',
    p_object_type: 'core.role_assignments',
    p_object_id: userId,
    p_before: null,
    p_after: {
      email,
      name,
      roles: ['SuperAdmin', 'SystemAdmin'],
      bootstrap: true,
    },
    p_ip: null,
    p_request_id: crypto.randomUUID(),
  });

  if (auditError) {
    console.warn('⚠️  Audit log entry failed (non-fatal):', auditError.message);
  } else {
    console.log('✅ Bootstrap audited');
  }

  console.log('\n🎉 Bootstrap completed successfully!');
  console.log('==================================================');
  console.log('Next steps:');
  console.log('1. Share the credential securely with the account holder');
  console.log(
    `2. They must sign in at ${(process.env.NEXT_PUBLIC_APP_URL || 'the deployment URL').replace(/\/$/, '')}/staff`
  );
  console.log('3. They will be forced to enrol MFA (TOTP + WebAuthn for SuperAdmin/SystemAdmin)');
  console.log('4. After MFA enrolment, the staff_accounts status becomes "active"');
  console.log('\nCredential (one time only):');
  console.log(`   ${credential}`);
  console.log('\n⚠️  This credential will NOT be shown again. Store it securely.');
}

program
  .name('bootstrap:first-admin')
  .description('Bootstrap the first SuperAdmin and SystemAdmin for InnovaSci Open Academy')
  .requiredOption('-e, --email <email>', 'Email for the first admin')
  .requiredOption('-n, --name <name>', 'Legal name for the first admin')
  .option(
    '-u, --supabase-url <url>',
    'Supabase URL (default: SUPABASE_URL env)',
    process.env.SUPABASE_URL
  )
  .option(
    '-k, --service-role-key <key>',
    'Service role key (default: SUPABASE_SERVICE_ROLE_KEY env)',
    process.env.SUPABASE_SERVICE_ROLE_KEY
  )
  .option('--dry-run', 'Check prerequisites without making changes')
  .action(async options => {
    if (!options.supabaseUrl || !options.serviceRoleKey) {
      console.error('❌ Supabase URL and Service Role Key are required');
      console.error(
        '   Set SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY environment variables or use --supabase-url/--service-role-key'
      );
      process.exit(1);
    }

    try {
      await createFirstAdmin({
        email: options.email,
        name: options.name,
        supabaseUrl: options.supabaseUrl,
        serviceRoleKey: options.serviceRoleKey,
        dryRun: options.dryRun || false,
      });
    } catch (err) {
      console.error('\n❌ Bootstrap failed:', err instanceof Error ? err.message : err);
      process.exit(1);
    }
  });

program.parse(process.argv);

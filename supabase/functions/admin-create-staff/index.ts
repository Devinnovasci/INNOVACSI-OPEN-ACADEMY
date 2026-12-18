/**
 * admin-create-staff Edge Function
 * Creates a staff account with role assignment
 * Only callable by verified SuperAdmin session
 */
import { createClient } from 'npm:@supabase/supabase-js@2';
import { verifyJWT } from '../_shared/auth.ts';

interface CreateStaffRequest {
  email: string;
  legal_name: string;
  display_name?: string;
  role_type: string;
  org_unit_type?: string;
  org_unit_id?: string;
  scope_start_date?: string; // ISO date
  scope_end_date?: string; // ISO date
}

Deno.serve(async (req: Request): Promise<Response> => {
  // Verify JWT and SuperAdmin role
  const authResult = await verifyJWT(req, ['SuperAdmin']);
  if (!authResult.valid) {
    return new Response(JSON.stringify({ error: authResult.error }), { status: authResult.status });
  }

  try {
    const body: CreateStaffRequest = await req.json();

    // Validate required fields
    if (!body.email || !body.legal_name || !body.role_type) {
      return new Response(
        JSON.stringify({ error: 'email, legal_name, and role_type are required' }),
        { status: 400 }
      );
    }

    // Validate role_type is valid enum
    const validRoles = [
      'AcademicDirector',
      'ProgrammeLead',
      'Instructor',
      'MentorTA',
      'AssociateModerator',
      'AdmissionOfficer',
      'ExaminationOfficer',
      'Registrar',
      'FinanceOfficer',
      'CurriculumQualityLead',
      'CareerServicesOfficer',
      'AlumniCommsOfficer',
      'Support',
      'SuperAdmin',
      'SystemAdmin',
      'DataProtectionOfficer',
    ];
    if (!validRoles.includes(body.role_type)) {
      return new Response(JSON.stringify({ error: 'Invalid role_type' }), { status: 400 });
    }

    // Platform roles must not have scope
    if (['SuperAdmin', 'SystemAdmin'].includes(body.role_type)) {
      if (body.org_unit_type || body.org_unit_id) {
        return new Response(JSON.stringify({ error: 'Platform roles cannot have scope' }), {
          status: 400,
        });
      }
    } else {
      // Non-platform roles must have scope
      if (!body.org_unit_type || !body.org_unit_id) {
        return new Response(
          JSON.stringify({ error: 'Non-platform roles require org_unit_type and org_unit_id' }),
          { status: 400 }
        );
      }
    }

    // Outside roles require scope dates
    if (['Instructor', 'MentorTA', 'AssociateModerator'].includes(body.role_type)) {
      if (!body.scope_start_date || !body.scope_end_date) {
        return new Response(
          JSON.stringify({
            error:
              'Instructor, MentorTA, and AssociateModerator require scope_start_date and scope_end_date',
          }),
          { status: 400 }
        );
      }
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

    // Call the api wrapper with the admin's JWT so core.has_role() sees the actor.
    const { data, error } = await supabase.rpc('create_staff_account', {
      p_email: body.email,
      p_legal_name: body.legal_name,
      p_display_name: body.display_name || body.legal_name,
      p_role_type: body.role_type,
      p_org_unit_type: body.org_unit_type || null,
      p_org_unit_id: body.org_unit_id || null,
      p_scope_start_date: body.scope_start_date || new Date().toISOString().split('T')[0],
      p_scope_end_date: body.scope_end_date || null,
    });

    if (error) {
      console.error('Database error:', error);
      return new Response(JSON.stringify({ error: error.message }), { status: 500 });
    }

    return new Response(
      JSON.stringify({ user_id: data, message: 'Staff account created. Invite sent.' }),
      { status: 201, headers: { 'Content-Type': 'application/json' } }
    );
  } catch (err) {
    console.error('Function error:', err);
    return new Response(JSON.stringify({ error: 'Internal error' }), { status: 500 });
  }
});

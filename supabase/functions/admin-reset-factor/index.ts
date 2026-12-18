/**
 * admin-reset-factor Edge Function
 * Initiates a factor reset request requiring two approvers
 * Only callable by verified SuperAdmin session
 */
import { createClient } from 'npm:@supabase/supabase-js@2';
import { verifyJWT } from '../_shared/auth.ts';

interface ResetFactorRequest {
  user_id: string;
  approver_1_id: string;
  approver_2_id: string;
}

Deno.serve(async (req: Request): Promise<Response> => {
  const authResult = await verifyJWT(req, ['SuperAdmin']);
  if (!authResult.valid) {
    return new Response(JSON.stringify({ error: authResult.error }), { status: authResult.status });
  }

  try {
    const body: ResetFactorRequest = await req.json();

    if (!body.user_id || !body.approver_1_id || !body.approver_2_id) {
      return new Response(
        JSON.stringify({ error: 'user_id, approver_1_id, and approver_2_id are required' }),
        { status: 400 }
      );
    }

    if (body.approver_1_id === body.approver_2_id) {
      return new Response(JSON.stringify({ error: 'Approvers must be different people' }), {
        status: 400,
      });
    }

    if (body.approver_1_id === body.user_id || body.approver_2_id === body.user_id) {
      return new Response(JSON.stringify({ error: 'Approvers cannot be the subject' }), {
        status: 400,
      });
    }

    const supabase = createClient(
      Deno.env.get('SUPABASE_URL')!,
      Deno.env.get('SUPABASE_SECRET_KEY')!,
      { auth: { persistSession: false } }
    );

    // Verify approvers exist and are staff
    const { data: approvers, error: approversError } = await supabase
      .from('core.staff_accounts')
      .select('user_id')
      .in('user_id', [body.approver_1_id, body.approver_2_id])
      .eq('status', 'active');

    if (approversError || !approvers || approvers.length !== 2) {
      return new Response(
        JSON.stringify({ error: 'Both approvers must be active staff members' }),
        { status: 400 }
      );
    }

    // Create factor reset request
    const { data, error } = await supabase
      .from('core.factor_reset_requests')
      .insert({
        user_id: body.user_id,
        requested_by: authResult.user_id!,
        approver_1: body.approver_1_id,
        approver_2: body.approver_2_id,
        status: 'pending',
      })
      .select('id')
      .single();

    if (error) {
      console.error('Database error:', error);
      return new Response(JSON.stringify({ error: error.message }), { status: 500 });
    }

    // Notify approvers via outbox
    await supabase.from('platform.outbox').insert([
      {
        event_type: 'factor_reset_requested',
        payload: {
          request_id: data.id,
          subject_user_id: body.user_id,
          approver_id: body.approver_1_id,
        },
      },
      {
        event_type: 'factor_reset_requested',
        payload: {
          request_id: data.id,
          subject_user_id: body.user_id,
          approver_id: body.approver_2_id,
        },
      },
    ]);

    return new Response(
      JSON.stringify({
        request_id: data.id,
        message: 'Factor reset requested. Two approvers notified.',
      }),
      { status: 201, headers: { 'Content-Type': 'application/json' } }
    );
  } catch (err) {
    console.error('Function error:', err);
    return new Response(JSON.stringify({ error: 'Internal error' }), { status: 500 });
  }
});

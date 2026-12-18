/**
 * stepup-issue Edge Function
 * Issues an email step-up challenge for students who cannot use authenticator
 * Called by student portal when step-up is required
 */
import { createClient } from 'npm:@supabase/supabase-js@2';
import { verifyJWT } from '../_shared/auth.ts';

interface StepUpIssueRequest {
  purpose: 'exam' | 'payment_change' | 'email_change' | 'phone_change' | 'profile_change';
}

Deno.serve(async (req: Request): Promise<Response> => {
  const authResult = await verifyJWT(req);
  if (!authResult.valid) {
    return new Response(JSON.stringify({ error: authResult.error }), { status: authResult.status });
  }

  try {
    const body: StepUpIssueRequest = await req.json();

    const validPurposes = [
      'exam',
      'payment_change',
      'email_change',
      'phone_change',
      'profile_change',
    ];
    if (!body.purpose || !validPurposes.includes(body.purpose)) {
      return new Response(JSON.stringify({ error: 'Valid purpose is required' }), { status: 400 });
    }

    const supabase = createClient(
      Deno.env.get('SUPABASE_URL')!,
      Deno.env.get('SUPABASE_SECRET_KEY')!,
      { auth: { persistSession: false } }
    );

    // Check if user is a student (not staff)
    const { data: staffAccount } = await supabase
      .from('core.staff_accounts')
      .select('user_id')
      .eq('user_id', authResult.user_id)
      .eq('status', 'active')
      .single();

    if (staffAccount) {
      return new Response(JSON.stringify({ error: 'Staff must use MFA, not step-up' }), {
        status: 400,
      });
    }

    // Issue challenge
    const { data, error } = await supabase.rpc('core.issue_stepup_challenge', {
      p_user_id: authResult.user_id!,
      p_purpose: body.purpose,
    });

    if (error) {
      console.error('Database error:', error);
      return new Response(JSON.stringify({ error: error.message }), { status: 500 });
    }

    // Generate the code (in real implementation, this would be sent via email)
    // For now, we return the challenge_id; the actual code is sent via Postmark
    // The code is generated inside the database function

    // Send email via Postmark (outbox pattern)
    await supabase.from('platform.outbox').insert({
      event_type: 'stepup_code_issued',
      payload: {
        user_id: authResult.user_id,
        challenge_id: data,
        purpose: body.purpose,
      },
    });

    return new Response(
      JSON.stringify({ challenge_id: data, message: 'Step-up code sent to your email' }),
      { status: 200, headers: { 'Content-Type': 'application/json' } }
    );
  } catch (err) {
    console.error('Function error:', err);
    return new Response(JSON.stringify({ error: 'Internal error' }), { status: 500 });
  }
});

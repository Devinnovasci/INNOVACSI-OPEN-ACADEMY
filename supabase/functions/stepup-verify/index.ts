/**
 * stepup-verify Edge Function
 * Verifies a step-up challenge code and creates a grant
 * Called by student portal after user enters the code
 */
import { createClient } from 'npm:@supabase/supabase-js@2';
import { verifyJWT } from '../_shared/auth.ts';

interface StepUpVerifyRequest {
  challenge_id: string;
  code: string;
}

Deno.serve(async (req: Request): Promise<Response> => {
  const authResult = await verifyJWT(req);
  if (!authResult.valid) {
    return new Response(JSON.stringify({ error: authResult.error }), { status: authResult.status });
  }

  try {
    const body: StepUpVerifyRequest = await req.json();

    if (!body.challenge_id || !body.code) {
      return new Response(JSON.stringify({ error: 'challenge_id and code are required' }), {
        status: 400,
      });
    }

    if (body.code.length !== 6 || !/^\d{6}$/.test(body.code)) {
      return new Response(JSON.stringify({ error: 'Code must be 6 digits' }), { status: 400 });
    }

    const supabase = createClient(
      Deno.env.get('SUPABASE_URL')!,
      Deno.env.get('SUPABASE_SECRET_KEY')!,
      { auth: { persistSession: false } }
    );

    // Verify the challenge belongs to this user
    const { data: challenge, error: challengeError } = await supabase
      .from('core.stepup_challenges')
      .select('user_id, purpose')
      .eq('id', body.challenge_id)
      .eq('user_id', authResult.user_id)
      .is('consumed_at', null)
      .gt('expires_at', new Date().toISOString())
      .single();

    if (challengeError || !challenge) {
      return new Response(JSON.stringify({ error: 'Invalid or expired challenge' }), {
        status: 400,
      });
    }

    // Verify code
    const { data: verified, error: verifyError } = await supabase.rpc(
      'core.verify_stepup_challenge',
      {
        p_challenge_id: body.challenge_id,
        p_code: body.code,
      }
    );

    if (verifyError) {
      console.error('Database error:', verifyError);
      return new Response(JSON.stringify({ error: verifyError.message }), { status: 500 });
    }

    if (!verified) {
      return new Response(JSON.stringify({ error: 'Invalid code' }), { status: 400 });
    }

    return new Response(
      JSON.stringify({
        message: 'Step-up verified. You can now proceed.',
        grant_duration_minutes: 30,
      }),
      { status: 200, headers: { 'Content-Type': 'application/json' } }
    );
  } catch (err) {
    console.error('Function error:', err);
    return new Response(JSON.stringify({ error: 'Internal error' }), { status: 500 });
  }
});

'use server';

import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';
import { createServerSupabase } from '@innovasci/auth/server';

export async function signOut() {
  const client = createServerSupabase();
  await client.auth.signOut();
  redirect('/sign-in');
}

export async function signIn(formData: FormData) {
  const client = createServerSupabase();
  const { error } = await client.auth.signInWithPassword({
    email: String(formData.get('email') ?? ''),
    password: String(formData.get('password') ?? ''),
  });
  if (error) redirect(`/sign-in?error=${encodeURIComponent(error.message)}`);
  redirect('/');
}

export async function setConsent(formData: FormData) {
  const client = createServerSupabase();
  const purpose = String(formData.get('purpose') ?? '');
  const granted = String(formData.get('granted') ?? '') === 'true';

  const { error } = await client.schema('engage').rpc('set_consent', {
    p_purpose: purpose,
    p_granted: granted,
    p_note: String(formData.get('note') ?? ''),
  });
  if (error) redirect(`/settings?error=${encodeURIComponent(error.message)}`);
  revalidatePath('/settings');
}

export async function requestProofOfEnrolment() {
  const client = createServerSupabase();
  const { error } = await client.schema('credentials').rpc('request_document', {
    p_type: 'proof_of_enrolment',
    p_note: 'Requested from the Student Portal',
  });
  if (error) redirect(`/documents?error=${encodeURIComponent(error.message)}`);
  revalidatePath('/documents');
}

export async function requestLeave(formData: FormData) {
  const client = createServerSupabase();
  const { error } = await client.schema('admissions').rpc('request_leave', {
    p_student: String(formData.get('student') ?? ''),
    p_from_run: String(formData.get('run') ?? ''),
    p_reason: String(formData.get('reason') ?? ''),
    p_evidence_ref: String(formData.get('evidence') ?? ''),
  });
  if (error) redirect(`/requests?error=${encodeURIComponent(error.message)}`);
  redirect('/requests?ok=1');
}

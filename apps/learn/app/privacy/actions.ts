'use server';

import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';
import { createServerSupabase } from '@innovasci/auth/server';

export async function acceptLegal(formData: FormData) {
  const client = createServerSupabase();
  const code = String(formData.get('code') ?? '');

  const { error } = await client.schema('ops').rpc('accept_legal_version', { p_code: code });
  if (error) redirect(`/privacy?error=${encodeURIComponent(error.message)}`);
  revalidatePath('/privacy');
}

export async function setConsent(formData: FormData) {
  const client = createServerSupabase();
  const purpose = String(formData.get('purpose') ?? '');
  const granted = String(formData.get('granted') ?? '') === 'true';

  const { error } = await client.schema('ops').rpc('record_consent', {
    p_purpose: purpose,
    p_granted: granted,
    p_channel: 'portal',
  });
  if (error) redirect(`/privacy?error=${encodeURIComponent(error.message)}`);
  revalidatePath('/privacy');
  revalidatePath('/settings');
}

export async function openRightsCase(formData: FormData) {
  const client = createServerSupabase();
  const kind = String(formData.get('kind') ?? '');

  const { error } = await client.schema('ops').rpc('open_rights_case', {
    p_kind: kind,
    p_note: String(formData.get('note') ?? '') || null,
  });
  if (error) redirect(`/privacy?error=${encodeURIComponent(error.message)}`);
  revalidatePath('/privacy');
}

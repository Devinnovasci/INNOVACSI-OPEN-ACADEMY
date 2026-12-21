'use server';

import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';
import { createServerSupabase } from '@innovasci/auth/server';

function back(message: string, kind: 'ok' | 'error' = 'ok'): never {
  redirect(`/privacy?${kind}=${encodeURIComponent(message)}`);
}

function errorMessage(error: { message?: string; details?: string } | null): string {
  if (!error) return 'Unknown error';
  return [error.message, error.details].filter(Boolean).join(' — ');
}

export async function logBreach(formData: FormData) {
  const client = createServerSupabase();
  const { error } = await client.schema('ops').rpc('log_breach', {
    p_summary: String(formData.get('summary') ?? ''),
    p_severity: String(formData.get('severity') ?? 'P3'),
    p_affected: Number(formData.get('affected') ?? 0) || null,
  });
  if (error) back(errorMessage(error), 'error');
  revalidatePath('/privacy');
  back('Breach logged. The NDPC notice is due within 72 hours when the law requires it.');
}

export async function notifyBreach(formData: FormData) {
  const client = createServerSupabase();
  const { error } = await client.schema('ops').rpc('breach_notified', {
    p_reference: String(formData.get('reference') ?? ''),
    p_who: String(formData.get('who') ?? 'ndpc'),
  });
  if (error) back(errorMessage(error), 'error');
  revalidatePath('/privacy');
  back('Notification recorded.');
}

export async function rightsStep(formData: FormData) {
  const client = createServerSupabase();
  const { error } = await client.schema('ops').rpc('rights_case_step', {
    p_case: String(formData.get('case_id') ?? ''),
    p_status: String(formData.get('status') ?? 'in_progress'),
    p_outcome: String(formData.get('outcome') ?? '') || null,
  });
  if (error) back(errorMessage(error), 'error');
  revalidatePath('/privacy');
  back('Rights case updated.');
}

export async function placeHold(formData: FormData) {
  const client = createServerSupabase();
  const { error } = await client.schema('ops').rpc('place_hold', {
    p_table: String(formData.get('table') ?? ''),
    p_subject_id: String(formData.get('subject_id') ?? '') || null,
    p_person: String(formData.get('person') ?? '') || null,
    p_case_ref: String(formData.get('case_ref') ?? ''),
    p_reason: String(formData.get('reason') ?? ''),
  });
  if (error) back(errorMessage(error), 'error');
  revalidatePath('/privacy');
  back('Legal hold placed. The sweep will leave that record alone.');
}

export async function releaseHold(formData: FormData) {
  const client = createServerSupabase();
  const { error } = await client.schema('ops').rpc('release_hold', {
    p_hold: String(formData.get('hold_id') ?? ''),
  });
  if (error) back(errorMessage(error), 'error');
  revalidatePath('/privacy');
  back('Legal hold released.');
}

export async function runRetentionDryRun() {
  const client = createServerSupabase();
  const { error } = await client.schema('ops').rpc('retention_sweep', { p_dry_run: true });
  if (error) back(errorMessage(error), 'error');
  revalidatePath('/privacy');
  back('Dry run finished; the counts are in the deletion log.');
}

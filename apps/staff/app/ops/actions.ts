'use server';

import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';
import { createServerSupabase } from '@innovasci/auth/server';

function back(message: string, kind: 'ok' | 'error' = 'ok'): never {
  redirect(`/ops?${kind}=${encodeURIComponent(message)}`);
}

function errorMessage(error: { message?: string; details?: string } | null): string {
  if (!error) return 'Unknown error';
  return [error.message, error.details].filter(Boolean).join(' — ');
}

export async function requestGate(formData: FormData) {
  const client = createServerSupabase();
  const { error } = await client.schema('ops').rpc('request_gate', {
    p_code: String(formData.get('code') ?? ''),
    p_evidence: String(formData.get('evidence') ?? ''),
  });
  if (error) back(errorMessage(error), 'error');
  revalidatePath('/ops');
  back('Gate asked for. The other approver confirms it.');
}

export async function approveGate(formData: FormData) {
  const client = createServerSupabase();
  const { error } = await client.schema('ops').rpc('approve_gate', {
    p_code: String(formData.get('code') ?? ''),
    p_evidence: String(formData.get('evidence') ?? '') || null,
  });
  if (error) back(errorMessage(error), 'error');
  revalidatePath('/ops');
  back('Gate passed and written to the audit log.');
}

export async function openIncident(formData: FormData) {
  const client = createServerSupabase();
  const { error } = await client.schema('ops').rpc('open_incident', {
    p_severity: String(formData.get('severity') ?? 'P3'),
    p_summary: String(formData.get('summary') ?? ''),
  });
  if (error) back(errorMessage(error), 'error');
  revalidatePath('/ops');
  back('Incident opened.');
}

export async function acknowledgeIncident(formData: FormData) {
  const client = createServerSupabase();
  const { error } = await client.schema('ops').rpc('acknowledge_incident', {
    p_reference: String(formData.get('reference') ?? ''),
  });
  if (error) back(errorMessage(error), 'error');
  revalidatePath('/ops');
  back('Incident acknowledged.');
}

export async function resolveIncident(formData: FormData) {
  const client = createServerSupabase();
  const postmortem = String(formData.get('postmortem') ?? '') || null;
  const { error } = await client.schema('ops').rpc('resolve_incident', {
    p_reference: String(formData.get('reference') ?? ''),
    p_postmortem_ref: postmortem,
  });
  if (error) back(errorMessage(error), 'error');
  revalidatePath('/ops');
  back(postmortem ? 'Incident closed with its review.' : 'Incident resolved; the review is due within 5 working days.');
}

export async function recordDrill(formData: FormData) {
  const client = createServerSupabase();
  const { error } = await client.schema('ops').rpc('record_restore_drill', {
    p_rto_minutes: Number(formData.get('rto') ?? 0),
    p_rpo_minutes: Number(formData.get('rpo') ?? 0),
    p_evidence: String(formData.get('evidence') ?? ''),
    p_note: String(formData.get('note') ?? '') || null,
  });
  if (error) back(errorMessage(error), 'error');
  revalidatePath('/ops');
  back('Restore drill recorded against the 4-hour and 1-hour targets.');
}

export async function setReleaseWindow(formData: FormData) {
  const client = createServerSupabase();
  const { error } = await client.schema('ops').rpc('set_release_window', {
    p_starts: String(formData.get('starts') ?? ''),
    p_ends: String(formData.get('ends') ?? ''),
    p_reason: String(formData.get('reason') ?? ''),
  });
  if (error) back(errorMessage(error), 'error');
  revalidatePath('/ops');
  back('Release freeze set.');
}

'use server';

import { revalidatePath } from 'next/cache';
import { createServerSupabase } from '@innovasci/auth/server';

export async function saveAnswers(instance: string, answers: Record<string, string>) {
  const client = createServerSupabase();
  const { error } = await client.schema('assessment').rpc('save_my_answers', {
    p_instance: instance,
    p_answers: answers,
  });
  return error?.message ?? null;
}

export async function submitInstance(instance: string) {
  const client = createServerSupabase();
  const { error } = await client.schema('assessment').rpc('submit_my_instance', { p_instance: instance });
  if (error) return error.message;
  revalidatePath(`/exam-client/${instance}`);
  return null;
}

/** Focus loss and fullscreen exit are reported, so the Examination Officer sees them (J §7). */
export async function reportEvent(instance: string, kind: string, payload: Record<string, unknown> = {}) {
  const client = createServerSupabase();
  await client.schema('assessment').from('proctoring_events').insert({
    instance_id: instance,
    kind,
    payload,
    flagged: kind === 'focus_loss',
  });
}

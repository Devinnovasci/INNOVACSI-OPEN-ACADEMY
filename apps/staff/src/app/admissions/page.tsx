import { redirect } from 'next/navigation';
import { getServerUser } from '@innovasci/auth/server';
import AdmissionClient from './AdmissionClient';

export const dynamic = 'force-dynamic';

export default async function AdmissionsPage() {
  let userId: string | null = null;
  try {
    const user = await getServerUser();
    userId = user?.id ?? null;
  } catch {
    userId = null;
  }
  if (!userId) redirect('/signin');
  return <AdmissionClient userId={userId} />;
}

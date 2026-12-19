import { redirect } from 'next/navigation';
import { getServerUser } from '@innovasci/auth/server';
import FinanceClient from './FinanceClient';

export const dynamic = 'force-dynamic';

export default async function FinancePage() {
  let userId: string | null = null;
  try {
    const user = await getServerUser();
    userId = user?.id ?? null;
  } catch {
    userId = null;
  }
  if (!userId) redirect('/signin');
  return <FinanceClient userId={userId} />;
}

import { redirect } from 'next/navigation';
import { getServerUser } from '@innovasci/auth/server';
import NoticeAdminClient from './NoticeAdminClient';

export const dynamic = 'force-dynamic';

export default async function NoticesPage() {
  let userId: string | null = null;
  try {
    const user = await getServerUser();
    userId = user?.id ?? null;
  } catch {
    userId = null;
  }
  if (!userId) redirect('/signin');
  return <NoticeAdminClient userId={userId} />;
}

import { notFound } from 'next/navigation';
import { PageHeader } from '@innovasci/ui';
import { requireStudent } from '@/lib/data';
import { ExamClient, type Paper } from './client';

export const dynamic = 'force-dynamic';

export default async function ExamClientPage({ params }: { params: { instance: string } }) {
  const { client } = await requireStudent();
  const { data, error } = await client.schema('assessment').rpc('instance_paper', { p_instance: params.instance });
  if (error || !data) notFound();

  const paper = data as unknown as Paper;

  return (
    <>
      <PageHeader
        title="Exam"
        lede="The timer comes from the server. Your answers save as you go and a dropped connection resumes where you stopped."
      />
      <ExamClient paper={paper} />
    </>
  );
}

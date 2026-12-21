import { requireStaffSession } from '@innovasci/auth/server';
import { Card, PageHeader, Table } from '@innovasci/ui';
import { formatDateTime } from '@/lib/format';

export const dynamic = 'force-dynamic';

export default async function PublicContent() {
  const { client } = await requireStaffSession(['AlumniCommsOfficer', 'SuperAdmin']);
  const { data: pages } = await client
    .schema('platform')
    .from('public_pages')
    .select('slug, title, status, updated_at')
    .order('sort_order');

  return (
    <>
      <PageHeader
        title="Public site content"
        lede="The prose pages of the public site. Catalogue, dates and fees are never edited here: they render from their group's data."
      />
      <Card title={`${(pages ?? []).length} pages`}>
        <Table head={['Page', 'Slug', 'Status', 'Updated']}>
          {(pages ?? []).map((page) => (
            <tr key={page.slug as string}>
              <td>{page.title as string}</td>
              <td className="mono">/{page.slug as string}</td>
              <td>{page.status as string}</td>
              <td>{formatDateTime(page.updated_at as string)}</td>
            </tr>
          ))}
        </Table>
      </Card>
    </>
  );
}

import { requireStaffSession } from '@innovasci/auth/server';
import { setFamilyStatus } from '../actions';
import { Badge, Card, Field, Notice, SubmitButton } from '@/components/ui';
import { formatDate, label } from '@/lib/format';

export const dynamic = 'force-dynamic';

type Family = {
  id: string;
  code: string;
  name: string;
  status: string;
  phased_out_at: string | null;
  domains: { code: string; name: string } | null;
};

type Level = { id: string; level: string; published_at: string | null; programme_id: string };
type Programme = { id: string; name: string; family_id: string; duration_months: number | null };
type MapRow = { family_id: string; rank: number; receiving_family_id: string; relationship_note: string | null };

const STATUSES = ['planned', 'open', 'consolidated', 'phased_out'];

export default async function Programmes({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { client, roles } = await requireStaffSession();
  const canDecide = roles.some((role) =>
    ['ProgrammeLead', 'AcademicDirector', 'SuperAdmin'].includes(role.role_type),
  );

  const [families, programmes, levels, map] = await Promise.all([
    client
      .schema('catalogue')
      .from('programme_families')
      .select('id, code, name, status, phased_out_at, domains(code, name)')
      .order('code'),
    client.schema('catalogue').from('programmes').select('id, name, family_id, duration_months'),
    client.schema('catalogue').from('levels').select('id, level, published_at, programme_id'),
    client
      .schema('catalogue')
      .from('nearest_family_map')
      .select('family_id, rank, receiving_family_id, relationship_note')
      .order('rank'),
  ]);

  const familyRows = (families.data ?? []) as unknown as Family[];
  const programmeRows = (programmes.data ?? []) as unknown as Programme[];
  const levelRows = (levels.data ?? []) as unknown as Level[];
  const mapRows = (map.data ?? []) as unknown as MapRow[];

  const byId = new Map(familyRows.map((family) => [family.id, family]));
  const levelsOf = (familyId: string) => {
    const ids = programmeRows.filter((p) => p.family_id === familyId).map((p) => p.id);
    return levelRows.filter((l) => ids.includes(l.programme_id));
  };

  return (
    <>
      <h1>Programmes</h1>
      <p className="lede">
        The catalogue is data: three Domains, thirty-three programme families and ninety-nine levels. A Programme Lead
        sees only the families inside their assignment (D69).
      </p>

      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}

      <Card title={`Families (${familyRows.length})`}>
        <table>
          <thead>
            <tr>
              <th>Code</th>
              <th>Name</th>
              <th>Domain</th>
              <th>Programmes</th>
              <th>Published levels</th>
              <th>Status</th>
              <th>Phased out</th>
            </tr>
          </thead>
          <tbody>
            {familyRows.map((family) => {
              const familyLevels = levelsOf(family.id);
              const published = familyLevels.filter((level) => level.published_at !== null).length;
              return (
                <tr key={family.id}>
                  <td className="mono">{family.code}</td>
                  <td>{family.name}</td>
                  <td>{family.domains ? `${family.domains.code} · ${family.domains.name}` : '—'}</td>
                  <td className="mono">{programmeRows.filter((p) => p.family_id === family.id).length}</td>
                  <td className="mono">
                    {published} / {familyLevels.length}
                  </td>
                  <td>
                    <Badge tone={family.status === 'phased_out' ? 'danger' : family.status === 'open' ? 'ok' : undefined}>
                      {label(family.status)}
                    </Badge>
                  </td>
                  <td>{family.phased_out_at ? formatDate(family.phased_out_at) : '—'}</td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </Card>

      {canDecide ? (
        <Card title="Change a family lifecycle">
          <form action={setFamilyStatus} className="inline">
            <Field
              label="Family"
              name="familyId"
              options={familyRows.map((f) => ({ value: f.id, label: `${f.code} · ${f.name}` }))}
              required
            />
            <Field label="Status" name="status" options={STATUSES.map((s) => ({ value: s, label: label(s) }))} required />
            <Field label="Reason" name="reason" placeholder="Recorded in the audit log" />
            <SubmitButton>Record</SubmitButton>
          </form>
          <p className="small">
            A family with an open cohort is never phased out: every admitted student is finished first (D76).
          </p>
        </Card>
      ) : null}

      <Card title="Where a small run may move (Annex A)">
        <p className="small">
          Every family carries three ranked receiving families. The relationship note is shown on the move offer, and an
          offer is never sent without one (D94).
        </p>
        <table>
          <thead>
            <tr>
              <th>Family</th>
              <th>First choice</th>
              <th>Second choice</th>
              <th>Third choice</th>
            </tr>
          </thead>
          <tbody>
            {familyRows.map((family) => {
              const rows = mapRows.filter((row) => row.family_id === family.id);
              return (
                <tr key={family.id}>
                  <td className="mono">{family.code}</td>
                  {[1, 2, 3].map((rank) => {
                    const row = rows.find((r) => r.rank === rank);
                    const receiving = row ? byId.get(row.receiving_family_id) : undefined;
                    return (
                      <td key={rank} className="small">
                        {receiving ? `${receiving.code} · ${receiving.name}` : '—'}
                        {row?.relationship_note ? <div className="mono">{row.relationship_note}</div> : null}
                      </td>
                    );
                  })}
                </tr>
              );
            })}
          </tbody>
        </table>
      </Card>
    </>
  );
}

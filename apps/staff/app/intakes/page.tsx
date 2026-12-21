import { requireStaffSession } from '@innovasci/auth/server';
import { createIntake } from '../actions';
import { Badge, Card, Field, Notice, SubmitButton } from '@/components/ui';
import { formatDate, label } from '@/lib/format';

export const dynamic = 'force-dynamic';

type Intake = { id: string; year: number; kind: string; start_monday: string; status: string };
type Cohort = { id: string; programme_id: string; intake_id: string; status: string; entry_level: string };
type Run = {
  id: string;
  cohort_id: string;
  level: string;
  starts_on: string;
  ends_on: string;
  results_on: string;
  publish_by: string;
  run_status: string;
  kind: string;
  delivery_mode: string | null;
  continuity: boolean;
  is_direct_entry: boolean;
};
type Programme = { id: string; name: string; family_id: string };
type Family = { id: string; code: string };
type Dates = {
  applications_open: string;
  consolidation_decision: string;
  admission_close: string;
};

export default async function Intakes({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { client, roles } = await requireStaffSession();
  const canPlan = roles.some((role) => ['AcademicDirector', 'SuperAdmin'].includes(role.role_type));

  const [intakes, cohorts, runs, programmes, families] = await Promise.all([
    client.schema('catalogue').from('intakes').select('id, year, kind, start_monday, status').order('start_monday', { ascending: false }),
    client.schema('catalogue').from('cohorts').select('id, programme_id, intake_id, status, entry_level'),
    client
      .schema('catalogue')
      .from('level_runs')
      .select('id, cohort_id, level, starts_on, ends_on, results_on, publish_by, run_status, kind, delivery_mode, continuity, is_direct_entry')
      .order('starts_on'),
    client.schema('catalogue').from('programmes').select('id, name, family_id'),
    client.schema('catalogue').from('programme_families').select('id, code'),
  ]);

  const intakeRows = (intakes.data ?? []) as unknown as Intake[];
  const cohortRows = (cohorts.data ?? []) as unknown as Cohort[];
  const runRows = (runs.data ?? []) as unknown as Run[];
  const programmeRows = (programmes.data ?? []) as unknown as Programme[];
  const familyRows = (families.data ?? []) as unknown as Family[];

  const familyOfProgramme = new Map(
    programmeRows.map((programme) => [
      programme.id,
      familyRows.find((family) => family.id === programme.family_id)?.code ?? '—',
    ]),
  );

  const dates = await Promise.all(
    intakeRows.map((intake) =>
      client
        .schema('catalogue')
        .rpc('intake_derived_dates', { p_intake: intake.id })
        .then((result) => ({ id: intake.id, row: ((result.data ?? []) as Dates[])[0] })),
    ),
  );
  const dateById = new Map(dates.map((entry) => [entry.id, entry.row]));

  return (
    <>
      <h1>Intakes and level runs</h1>
      <p className="lede">
        Every date is computed from the intake start Monday and the figures held in settings, so a change of policy is a
        change of data, never of code (B-AC-15).
      </p>

      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}

      {canPlan ? (
        <Card title="Plan an intake">
          <form action={createIntake} className="inline">
            <Field label="Year" name="year" type="number" required defaultValue={new Date().getFullYear() + 1} />
            <Field
              label="Kind"
              name="kind"
              options={[
                { value: 'regular', label: 'Regular (January, May, September)' },
                { value: 'direct_entry', label: 'Direct entry (April only)' },
              ]}
              required
            />
            <Field label="Start Monday" name="startMonday" type="date" required />
            <SubmitButton>Plan</SubmitButton>
          </form>
          <p className="small">A direct-entry intake starts in April; a run starts on a Monday and runs 13 weeks.</p>
        </Card>
      ) : null}

      {intakeRows.map((intake) => {
        const derived = dateById.get(intake.id);
        const intakeCohorts = cohortRows.filter((cohort) => cohort.intake_id === intake.id);
        return (
          <Card
            key={intake.id}
            title={`${intake.year} · ${label(intake.kind)} · starts ${formatDate(intake.start_monday)}`}
            actions={<Badge tone={intake.status === 'open' ? 'ok' : undefined}>{label(intake.status)}</Badge>}
          >
            <div className="grid">
              <div className="stat">
                <div className="label">Applications open</div>
                <div className="value">{formatDate(derived?.applications_open)}</div>
              </div>
              <div className="stat">
                <div className="label">Consolidation decision</div>
                <div className="value">{formatDate(derived?.consolidation_decision)}</div>
              </div>
              <div className="stat">
                <div className="label">Admission closes</div>
                <div className="value">{formatDate(derived?.admission_close)}</div>
              </div>
              <div className="stat">
                <div className="label">Cohorts</div>
                <div className="value">{intakeCohorts.length}</div>
              </div>
            </div>

            {intakeCohorts.length === 0 ? (
              <p className="small">No cohort yet. The Registrar creates a cohort for a programme in this intake.</p>
            ) : (
              <table>
                <thead>
                  <tr>
                    <th>Family</th>
                    <th>Level</th>
                    <th>Starts</th>
                    <th>Results</th>
                    <th>Publish by</th>
                    <th>Kind</th>
                    <th>Mode</th>
                    <th>Status</th>
                  </tr>
                </thead>
                <tbody>
                  {runRows
                    .filter((run) => intakeCohorts.some((cohort) => cohort.id === run.cohort_id))
                    .map((run) => {
                      const cohort = intakeCohorts.find((c) => c.id === run.cohort_id);
                      return (
                        <tr key={run.id}>
                          <td className="mono">
                            {cohort ? familyOfProgramme.get(cohort.programme_id) : '—'}
                            {run.continuity ? ' · continuity' : ''}
                          </td>
                          <td>{label(run.level)}</td>
                          <td>{formatDate(run.starts_on)}</td>
                          <td>{formatDate(run.results_on)}</td>
                          <td>{formatDate(run.publish_by)}</td>
                          <td className="small">{label(run.kind)}</td>
                          <td className="small">{run.delivery_mode ? label(run.delivery_mode) : '—'}</td>
                          <td>
                            <Badge
                              tone={
                                run.run_status === 'activated'
                                  ? 'ok'
                                  : ['consolidated', 'postponed', 'cancelled'].includes(run.run_status)
                                    ? 'danger'
                                    : undefined
                              }
                            >
                              {label(run.run_status)}
                            </Badge>
                          </td>
                        </tr>
                      );
                    })}
                </tbody>
              </table>
            )}
          </Card>
        );
      })}
    </>
  );
}

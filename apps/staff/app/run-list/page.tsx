import { requireStaffSession } from '@innovasci/auth/server';
import { answerMoveOffer, approveRunList, recordRunCheck, startConsolidation } from '../actions';
import { Badge, Card, Field, Notice, SubmitButton } from '@/components/ui';
import { formatDate, formatDateTime, label } from '@/lib/format';

export const dynamic = 'force-dynamic';

type RunList = { id: string; intake_id: string; status: string; approved_at: string | null; notes: string | null };
type Item = {
  id: string;
  run_list_id: string;
  level_run_id: string;
  committed_count: number;
  content_ok: boolean;
  staff_ok: boolean;
  margin_ok: boolean;
  decision: string;
  reason: string | null;
};
type Run = { id: string; level: string; starts_on: string; run_status: string; cohort_id: string };
type Cohort = { id: string; programme_id: string };
type Programme = { id: string; family_id: string };
type Family = { id: string; code: string };
type Intake = { id: string; year: number; start_monday: string };
type Offer = {
  id: string;
  student_id: string;
  source_run_id: string;
  receiving_run_id: string | null;
  reason: string;
  relationship_note: string | null;
  due_on: string;
  answer: string;
};
type Round = { id: string; intake_id: string; decided_on: string; map_version: number };

export default async function RunList({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { client, roles } = await requireStaffSession();
  const isDirector = roles.some((role) => ['AcademicDirector', 'SuperAdmin'].includes(role.role_type));

  const [lists, items, runs, cohorts, programmes, families, intakes, offers, rounds] = await Promise.all([
    client.schema('catalogue').from('run_lists').select('id, intake_id, status, approved_at, notes').order('created_at', { ascending: false }),
    client
      .schema('catalogue')
      .from('run_list_items')
      .select('id, run_list_id, level_run_id, committed_count, content_ok, staff_ok, margin_ok, decision, reason'),
    client.schema('catalogue').from('level_runs').select('id, level, starts_on, run_status, cohort_id'),
    client.schema('catalogue').from('cohorts').select('id, programme_id'),
    client.schema('catalogue').from('programmes').select('id, family_id'),
    client.schema('catalogue').from('programme_families').select('id, code'),
    client.schema('catalogue').from('intakes').select('id, year, start_monday').order('start_monday', { ascending: false }),
    client
      .schema('catalogue')
      .from('move_offers')
      .select('id, student_id, source_run_id, receiving_run_id, reason, relationship_note, due_on, answer')
      .order('offered_at', { ascending: false })
      .limit(40),
    client.schema('catalogue').from('consolidation_rounds').select('id, intake_id, decided_on, map_version').order('decided_on', { ascending: false }),
  ]);

  const listRows = (lists.data ?? []) as unknown as RunList[];
  const itemRows = (items.data ?? []) as unknown as Item[];
  const runRows = (runs.data ?? []) as unknown as Run[];
  const cohortRows = (cohorts.data ?? []) as unknown as Cohort[];
  const programmeRows = (programmes.data ?? []) as unknown as Programme[];
  const familyRows = (families.data ?? []) as unknown as Family[];
  const intakeRows = (intakes.data ?? []) as unknown as Intake[];
  const offerRows = (offers.data ?? []) as unknown as Offer[];
  const roundRows = (rounds.data ?? []) as unknown as Round[];

  const familyOfRun = (runId: string) => {
    const run = runRows.find((r) => r.id === runId);
    const cohort = run ? cohortRows.find((c) => c.id === run.cohort_id) : undefined;
    const programme = cohort ? programmeRows.find((p) => p.id === cohort.programme_id) : undefined;
    const family = programme ? familyRows.find((f) => f.id === programme.family_id) : undefined;
    return { run, family: family?.code ?? '—' };
  };

  return (
    <>
      <h1>Run list and consolidation</h1>
      <p className="lede">
        A run is never activated without an approved list (D95). A new Beginner run below ten committed students is
        consolidated, and its students are offered the nearest family with the relationship note (D94).
      </p>

      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}

      {listRows.length === 0 ? (
        <Card title="No run list yet">
          <p className="small">The Registrar opens the list for an intake once the cohorts are created.</p>
        </Card>
      ) : (
        listRows.map((list) => {
          const intake = intakeRows.find((i) => i.id === list.intake_id);
          const listItems = itemRows.filter((item) => item.run_list_id === list.id);
          return (
            <Card
              key={list.id}
              title={`Intake ${intake ? `${intake.year} · ${formatDate(intake.start_monday)}` : '—'}`}
              actions={<Badge tone={list.status === 'approved' ? 'ok' : 'warn'}>{label(list.status)}</Badge>}
            >
              <table>
                <thead>
                  <tr>
                    <th>Family</th>
                    <th>Level</th>
                    <th>Starts</th>
                    <th>Committed</th>
                    <th>Content</th>
                    <th>Staff</th>
                    <th>Margin</th>
                    <th>Decision</th>
                    <th>Check</th>
                  </tr>
                </thead>
                <tbody>
                  {listItems.map((item) => {
                    const { run, family } = familyOfRun(item.level_run_id);
                    return (
                      <tr key={item.id}>
                        <td className="mono">{family}</td>
                        <td>{run ? label(run.level) : '—'}</td>
                        <td>{formatDate(run?.starts_on)}</td>
                        <td className="mono">{item.committed_count}</td>
                        <td>{item.content_ok ? 'Yes' : 'No'}</td>
                        <td>{item.staff_ok ? 'Yes' : 'No'}</td>
                        <td>{item.margin_ok ? 'Yes' : 'No'}</td>
                        <td>
                          <Badge tone={item.decision === 'approve' ? 'ok' : item.decision === 'remove' ? 'danger' : undefined}>
                            {label(item.decision)}
                          </Badge>
                        </td>
                        <td>
                          <form action={recordRunCheck} className="inline">
                            <input type="hidden" name="runId" value={item.level_run_id} />
                            <label className="small">
                              <input type="checkbox" name="contentOk" defaultChecked={item.content_ok} /> Content
                            </label>
                            <label className="small">
                              <input type="checkbox" name="staffOk" defaultChecked={item.staff_ok} /> Staff
                            </label>
                            <label className="small">
                              <input type="checkbox" name="marginOk" defaultChecked={item.margin_ok} /> Margin
                            </label>
                            <SubmitButton quiet>Record</SubmitButton>
                          </form>
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>

              <div className="inline">
                {isDirector && list.status !== 'approved' ? (
                  <form action={approveRunList} className="inline">
                    <input type="hidden" name="listId" value={list.id} />
                    <Field label="Notes" name="notes" placeholder="Approved in one batch" />
                    <SubmitButton>Approve the list</SubmitButton>
                  </form>
                ) : null}
                <form action={startConsolidation} className="inline">
                  <input type="hidden" name="intakeId" value={list.intake_id} />
                  <SubmitButton quiet>Decide consolidation</SubmitButton>
                </form>
              </div>
            </Card>
          );
        })
      )}

      <Card title="Consolidation rounds">
        {roundRows.length === 0 ? (
          <p className="small">No round has been decided.</p>
        ) : (
          <table>
            <thead>
              <tr>
                <th>Decided</th>
                <th>Intake</th>
                <th>Map version</th>
              </tr>
            </thead>
            <tbody>
              {roundRows.map((round) => {
                const intake = intakeRows.find((i) => i.id === round.intake_id);
                return (
                  <tr key={round.id}>
                    <td>{formatDateTime(round.decided_on)}</td>
                    <td>{intake ? `${intake.year} · ${formatDate(intake.start_monday)}` : '—'}</td>
                    <td className="mono">{round.map_version}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        )}
      </Card>

      <Card title="Move offers">
        {offerRows.length === 0 ? (
          <p className="small">No student has been offered a move.</p>
        ) : (
          <table>
            <thead>
              <tr>
                <th>Family</th>
                <th>Reason</th>
                <th>Relationship note</th>
                <th>Due</th>
                <th>Answer</th>
                <th>Record an answer</th>
              </tr>
            </thead>
            <tbody>
              {offerRows.map((offer) => {
                const { family } = familyOfRun(offer.source_run_id);
                return (
                  <tr key={offer.id}>
                    <td className="mono">{family}</td>
                    <td className="small">{label(offer.reason)}</td>
                    <td className="small">{offer.relationship_note ?? '—'}</td>
                    <td>{formatDate(offer.due_on)}</td>
                    <td>
                      <Badge tone={offer.answer === 'accept' ? 'ok' : offer.answer === 'decline' ? 'danger' : undefined}>
                        {label(offer.answer)}
                      </Badge>
                    </td>
                    <td>
                      <form action={answerMoveOffer} className="inline">
                        <input type="hidden" name="offerId" value={offer.id} />
                        <Field
                          label="Answer"
                          name="answer"
                          options={[
                            { value: 'accept', label: 'Accepted' },
                            { value: 'decline', label: 'Declined' },
                            { value: 'defer', label: 'Deferred' },
                          ]}
                          defaultValue={offer.answer}
                          required
                        />
                        <Field label="Note" name="note" placeholder="What the student said" />
                        <SubmitButton quiet>Record</SubmitButton>
                      </form>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        )}
        <p className="small">Silence after the window is a deferral with the fee held, never a move (D94).</p>
      </Card>
    </>
  );
}

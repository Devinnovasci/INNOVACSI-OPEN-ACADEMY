import { holdsRole, requireStaffSession } from '@innovasci/auth/server';
import { Badge, Card, Field, Notice, SubmitButton } from '@/components/ui';
import { formatDate, formatDateTime, label } from '@/lib/format';
import { logBreach, notifyBreach, placeHold, releaseHold, rightsStep, runRetentionDryRun } from './actions';

export const dynamic = 'force-dynamic';

const RIGHTS_STATUS = [
  { value: 'identity_pending', label: 'Identity pending' },
  { value: 'in_progress', label: 'In progress' },
  { value: 'awaiting_person', label: 'Awaiting the person' },
  { value: 'closed', label: 'Closed' },
  { value: 'refused', label: 'Refused' },
];

export default async function Privacy({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { client, roles } = await requireStaffSession(['DataProtectionOfficer', 'SuperAdmin', 'SystemAdmin']);
  const isDpo = holdsRole(roles, 'DataProtectionOfficer');

  const [cases, breaches, processing, transfers, dpias, rules, deletions, holds, registry, documents, dueRegisters] =
    await Promise.all([
      client.schema('ops').from('v_rights_due').select('*').order('due_on').limit(30),
      client.schema('ops').from('v_breaches_due').select('*').order('discovered_at', { ascending: false }).limit(20),
      client.schema('ops').from('processing_register').select('*').order('name'),
      client.schema('ops').from('transfer_register').select('*').order('processor'),
      client.schema('ops').from('dpia_register').select('*').order('name'),
      client.schema('ops').from('retention_rules').select('*').order('data_class'),
      client.schema('ops').from('deletion_log').select('*').order('run_at', { ascending: false }).limit(10),
      client.schema('ops').from('legal_holds').select('*').is('closed_at', null).order('opened_at', { ascending: false }),
      client.schema('ops').from('export_registry').select('schema_name', { count: 'exact', head: true }),
      client.schema('ops').from('legal_documents').select('code, title, owner_role').order('sort_order'),
      client.schema('ops').from('v_registers_due').select('*').limit(30),
    ]);

  return (
    <>
      <h1>Privacy and registers</h1>
      <p className="lede">
        The Data Protection Officer opens and closes every case. Grades, payments and exam instances are read only inside
        an open case, and the read is logged.
      </p>
      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}

      <Card title="Rights cases">
        {(cases.data ?? []).length === 0 ? (
          <p>No open case.</p>
        ) : (
          <table>
            <thead>
              <tr>
                <th>Kind</th>
                <th>State</th>
                <th>Received</th>
                <th>Answer by</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {(cases.data ?? []).map((row) => (
                <tr key={row.id as string}>
                  <td>{label(row.kind as string)}</td>
                  <td>
                    {label(row.status as string)}
                    {row.overdue ? <Badge tone="danger">overdue</Badge> : null}
                  </td>
                  <td>{formatDate(row.received_at as string)}</td>
                  <td>{formatDate(row.due_on as string)}</td>
                  <td>
                    {isDpo ? (
                      <form action={rightsStep} className="row">
                        <input type="hidden" name="case_id" value={row.id as string} />
                        <select name="status" defaultValue="in_progress" aria-label="Case state">
                          {RIGHTS_STATUS.map((option) => (
                            <option key={option.value} value={option.value}>
                              {option.label}
                            </option>
                          ))}
                        </select>
                        <input name="outcome" placeholder="Outcome" aria-label="Outcome" />
                        <SubmitButton quiet>Update</SubmitButton>
                      </form>
                    ) : null}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </Card>

      <Card title="Breaches">
        <p className="small">The NDPC is notified within 72 hours when the law requires it.</p>
        <ul>
          {(breaches.data ?? []).map((row) => (
            <li key={row.reference as string} className="row">
              <span>{row.reference as string}</span>
              <Badge tone={row.severity === 'P1' ? 'danger' : 'warn'}>{row.severity as string}</Badge>
              <span className="small">
                discovered {formatDateTime(row.discovered_at as string)} · notice by{' '}
                {formatDateTime(row.ndpc_due as string)}
              </span>
              {row.overdue ? <Badge tone="danger">overdue</Badge> : null}
              {isDpo ? (
                <form action={notifyBreach} className="row">
                  <input type="hidden" name="reference" value={row.reference as string} />
                  <select name="who" defaultValue="ndpc" aria-label="Who is notified">
                    <option value="ndpc">NDPC</option>
                    <option value="individuals">Affected people</option>
                  </select>
                  <SubmitButton quiet>Record notice</SubmitButton>
                </form>
              ) : null}
            </li>
          ))}
        </ul>
        <form action={logBreach} className="stack">
          <Field
            label="Severity"
            name="severity"
            options={[
              { value: 'P1', label: 'P1' },
              { value: 'P2', label: 'P2' },
              { value: 'P3', label: 'P3' },
              { value: 'P4', label: 'P4' },
            ]}
          />
          <label className="field">
            What happened
            <textarea name="summary" rows={3} required />
          </label>
          <Field label="People affected" name="affected" type="number" />
          <SubmitButton>Log a breach</SubmitButton>
        </form>
      </Card>

      <Card title="Registers due for review">
        {(dueRegisters.data ?? []).length === 0 ? (
          <p>Nothing is due in the next 30 days.</p>
        ) : (
          <ul>
            {(dueRegisters.data ?? []).map((row) => (
              <li key={`${row.register}-${row.name}`} className="row">
                <span>{label(row.register as string)}</span>
                <span>{row.name as string}</span>
                <span className="small">review by {formatDate(row.review_on as string)}</span>
                <span className="small">{label(row.owner_role as string)}</span>
              </li>
            ))}
          </ul>
        )}
      </Card>

      <Card title="Processing register">
        <table>
          <thead>
            <tr>
              <th>Name</th>
              <th>Purpose</th>
              <th>Lawful basis</th>
              <th>Retention</th>
              <th>Owner</th>
              <th>Review</th>
            </tr>
          </thead>
          <tbody>
            {(processing.data ?? []).map((row) => (
              <tr key={row.id as string}>
                <td>{row.name as string}</td>
                <td className="small">{row.purpose as string}</td>
                <td className="small">{row.lawful_basis as string}</td>
                <td className="small">{row.retention as string}</td>
                <td className="small">{label(row.owner_role as string)}</td>
                <td>{formatDate(row.review_on as string)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </Card>

      <Card title="Transfer register">
        <table>
          <thead>
            <tr>
              <th>Processor</th>
              <th>Country</th>
              <th>Route</th>
              <th>Safeguard</th>
              <th>Review</th>
            </tr>
          </thead>
          <tbody>
            {(transfers.data ?? []).map((row) => (
              <tr key={row.id as string}>
                <td>{row.processor as string}</td>
                <td>{row.country as string}</td>
                <td className="small">{row.transfer_route as string}</td>
                <td className="small">{row.safeguards as string}</td>
                <td>{formatDate(row.review_on as string)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </Card>

      <Card title="DPIAs">
        <ul>
          {(dpias.data ?? []).map((row) => (
            <li key={row.id as string} className="row">
              <span>{row.name as string}</span>
              <Badge tone={row.status === 'signed' ? 'ok' : 'warn'}>{row.status as string}</Badge>
              <span className="small">{row.feature_gate ? `gate ${row.feature_gate as string}` : 'no gate'}</span>
            </li>
          ))}
        </ul>
      </Card>

      <Card title="Retention">
        <p className="small">
          The sweep deletes on schedule, honours a legal hold, and writes counts only. A dry run changes nothing.
        </p>
        <form action={runRetentionDryRun}>
          <SubmitButton quiet>Dry run the sweep</SubmitButton>
        </form>
        <table>
          <thead>
            <tr>
              <th>Class</th>
              <th>Table</th>
              <th>Period</th>
              <th>Owner</th>
            </tr>
          </thead>
          <tbody>
            {(rules.data ?? []).map((row) => (
              <tr key={row.id as string}>
                <td>{row.data_class as string}</td>
                <td>
                  {row.schema_name as string}.{row.table_name as string}
                </td>
                <td>{row.period_months as number} months</td>
                <td className="small">{label(row.owner_role as string)}</td>
              </tr>
            ))}
          </tbody>
        </table>
        <h3>Deletion log</h3>
        <ul>
          {(deletions.data ?? []).map((row) => (
            <li key={row.id as number}>
              {formatDateTime(row.run_at as string)} · {row.table_name as string} · {row.rows_deleted as number} rows
              {row.dry_run ? ' (dry run)' : ''}
            </li>
          ))}
        </ul>
      </Card>

      <Card title="Legal holds">
        <ul>
          {(holds.data ?? []).map((row) => (
            <li key={row.id as string} className="row">
              <span>
                {row.subject_table as string} · case {row.case_ref as string} · {row.reason as string}
              </span>
              <form action={releaseHold}>
                <input type="hidden" name="hold_id" value={row.id as string} />
                <SubmitButton quiet>Release</SubmitButton>
              </form>
            </li>
          ))}
        </ul>
        <form action={placeHold} className="stack">
          <Field label="Table" name="table" placeholder="assessment.exam_instances" required />
          <Field label="Record id" name="subject_id" />
          <Field label="Person" name="person" placeholder="uuid" />
          <Field label="Case reference" name="case_ref" required />
          <Field label="Reason" name="reason" required />
          <SubmitButton>Place a hold</SubmitButton>
        </form>
      </Card>

      <Card title="Export and legal pages">
        <p>
          {registry.count ?? 0} tables are registered for a data export. A new table must register or the invariant test
          fails.
        </p>
        <ul>
          {(documents.data ?? []).map((row) => (
            <li key={row.code as string} className="row">
              <span>{row.title as string}</span>
              <span className="small">{label(row.owner_role as string)}</span>
            </li>
          ))}
        </ul>
      </Card>
    </>
  );
}

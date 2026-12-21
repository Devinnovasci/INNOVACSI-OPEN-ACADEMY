import { requireStaffSession } from '@innovasci/auth/server';
import { approveFactorReset, refuseFactorReset, requestFactorReset } from '../actions';
import { Badge, Card, Field, Notice, SubmitButton } from '@/components/ui';
import { formatDate, formatDateTime, label } from '@/lib/format';

export const dynamic = 'force-dynamic';

export default async function Recovery({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { client } = await requireStaffSession(['Support', 'SuperAdmin', 'ExaminationOfficer']);

  const [students, resets] = await Promise.all([
    client.schema('core').from('v_student_security').select('*').order('display_name').limit(100),
    client.schema('core').from('factor_resets').select('id, subject_user, subject_kind, status, identity_check, approver_1, approver_2, created_at, note').order('created_at', { ascending: false }).limit(50),
  ]);

  const studentOptions = (students.data ?? []).map((student) => ({
    value: student.user_id as string,
    label: `${student.display_name} · ${student.email}`,
  }));

  return (
    <>
      <h1>Student recovery</h1>
      <p className="lede">
        A lost factor is recovered after an identity check by Support and a second Support officer's approval. Every
        session is revoked and the student re-enrols (D103, CF4).
      </p>

      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}

      <Card title="Record an identity check">
        <form action={requestFactorReset} className="inline">
          <Field label="Student" name="subjectUserId" options={studentOptions} required />
          <Field
            label="Identity check"
            name="identityCheck"
            options={[
              { value: 'video', label: 'Live video call' },
              { value: 'selfie_vs_passport_photo', label: 'Selfie against passport photo' },
              { value: 'not_applicable', label: 'Not applicable' },
            ]}
            required
          />
          <Field label="Note" name="note" />
          <SubmitButton>Record check</SubmitButton>
        </form>
      </Card>

      <Card title="Factor resets">
        <table>
          <thead>
            <tr>
              <th>Student</th>
              <th>Kind</th>
              <th>Check</th>
              <th>Status</th>
              <th>Requested</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {(resets.data ?? []).map((row) => (
              <tr key={row.id as string}>
                <td className="mono small">{row.subject_user as string}</td>
                <td>{label(row.subject_kind as string)}</td>
                <td className="small">{label(row.identity_check as string)}</td>
                <td>
                  <Badge tone={row.status === 'approved' ? 'ok' : row.status === 'refused' ? 'danger' : 'warn'}>
                    {label(row.status as string)}
                  </Badge>
                </td>
                <td className="small">{formatDateTime(row.created_at as string)}</td>
                <td>
                  {row.status === 'pending' ? (
                    <div className="inline">
                      <form action={approveFactorReset} className="inline">
                        <input type="hidden" name="resetId" value={row.id as string} />
                        <input name="note" aria-label="Identity check note" placeholder="Note" />
                        <SubmitButton quiet>Approve</SubmitButton>
                      </form>
                      <form action={refuseFactorReset} className="inline">
                        <input type="hidden" name="resetId" value={row.id as string} />
                        <input name="note" aria-label="Reason for the reset" placeholder="Reason" required />
                        <SubmitButton quiet>Refuse</SubmitButton>
                      </form>
                    </div>
                  ) : null}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        {(resets.data ?? []).length === 0 ? <p className="muted">No reset requested.</p> : null}
      </Card>

      <Card title="Student factors">
        <table>
          <thead>
            <tr>
              <th>Student</th>
              <th>Status</th>
              <th>Factor</th>
              <th>Enrolled</th>
              <th>Assurance</th>
            </tr>
          </thead>
          <tbody>
            {(students.data ?? []).map((student) => (
              <tr key={student.user_id as string}>
                <td>{student.display_name as string}</td>
                <td>{label(student.status as string)}</td>
                <td>{label(student.factor_type as string)}</td>
                <td className="small">{formatDate(student.second_factor_enrolled_at as string | null)}</td>
                <td>
                  {student.reduced_assurance ? <Badge tone="warn">Email code</Badge> : <Badge tone="ok">Strong</Badge>}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </Card>
    </>
  );
}

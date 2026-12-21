import { requireStaffSession } from "@innovasci/auth/server";
import {
  checkPoolIdentity,
  decidePoolApplication,
  onboardPoolMember,
  recordPoolProbation,
  reapprovePoolMember,
  removeFromPool,
} from "../actions";
import {
  Badge,
  Card,
  Field,
  Notice,
  Stat,
  SubmitButton,
} from "@/components/ui";
import { formatDate, label } from "@/lib/format";

export const dynamic = "force-dynamic";

type Member = {
  id: string;
  person_id: string;
  role: string;
  status: string;
  eval_avg: number | null;
  onboarding_hours: number | null;
  contract_ref: string | null;
  onboarded_at: string | null;
  approved_until: string | null;
  domain_id: string;
  left_reason: string | null;
};

type Application = {
  id: string;
  pool_member_id: string;
  highest_degree: string | null;
  years_practice: number;
  teaching_experience: boolean;
  identity_checked_at: string | null;
  panel_outcome: string | null;
};

export default async function Pool({
  searchParams,
}: {
  searchParams: { ok?: string; error?: string };
}) {
  const { client, roles } = await requireStaffSession();
  const isOfficer = roles.some((role) =>
    ["AdmissionOfficer", "SuperAdmin"].includes(role.role_type),
  );
  const canPanel = roles.some((role) =>
    [
      "ProgrammeLead",
      "CurriculumQualityLead",
      "AcademicDirector",
      "SuperAdmin",
    ].includes(role.role_type),
  );

  const [members, applications, courses] = await Promise.all([
    client
      .schema("learning")
      .from("pool_members")
      .select("*")
      .order("created_at", { ascending: false })
      .limit(200),
    client
      .schema("learning")
      .from("pool_applications")
      .select("*")
      .order("created_at", { ascending: false })
      .limit(200),
    client
      .schema("catalogue")
      .from("courses")
      .select("id, code, title")
      .order("code")
      .limit(200),
  ]);

  const rows = (members.data ?? []) as Member[];
  const apps = (applications.data ?? []) as Application[];
  const appByMember = new Map(apps.map((app) => [app.pool_member_id, app]));
  const courseOptions = (courses.data ?? []).map((course) => ({
    value: course.id as string,
    label: `${course.code as string} · ${course.title as string}`,
  }));

  return (
    <>
      <h1>The pool</h1>
      <p className="lede">
        Applicants apply, the Admission Officer checks identity, the Programme
        Lead and the Curriculum and Quality Lead decide, and onboarding plus a
        contract come before the first assignment (CF8). An evaluation below 3.5
        takes a person off the bench until cleared.
      </p>

      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? (
        <Notice kind="error">{searchParams.error}</Notice>
      ) : null}

      <div className="stats">
        <Stat
          label="Listed"
          value={rows.filter((row) => row.status === "listed").length}
        />
        <Stat
          label="On probation"
          value={rows.filter((row) => row.status === "probation").length}
        />
        <Stat
          label="Applied"
          value={rows.filter((row) => row.status === "applied").length}
        />
        <Stat
          label="Off the bench"
          value={rows.filter((row) => row.status === "left").length}
        />
      </div>

      <Card title="Bench">
        <table>
          <thead>
            <tr>
              <th>Person</th>
              <th>Role</th>
              <th>Status</th>
              <th>Evaluation</th>
              <th>Onboarding</th>
              <th>Approved until</th>
              <th>Next step</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((row) => {
              const application = appByMember.get(row.id);
              return (
                <tr key={row.id}>
                  <td className="mono small">{row.person_id}</td>
                  <td className="small">{label(row.role)}</td>
                  <td>
                    <Badge
                      tone={
                        row.status === "listed"
                          ? "ok"
                          : row.status === "left"
                            ? "danger"
                            : "warn"
                      }
                    >
                      {label(row.status)}
                    </Badge>
                  </td>
                  <td>{row.eval_avg ?? "—"}</td>
                  <td className="small">
                    {row.onboarding_hours ? `${row.onboarding_hours} h` : "—"}
                    {row.contract_ref ? (
                      <span className="mono small"> · {row.contract_ref}</span>
                    ) : null}
                  </td>
                  <td className="small">{formatDate(row.approved_until)}</td>
                  <td>
                    <div className="row">
                      {application &&
                      !application.identity_checked_at &&
                      isOfficer ? (
                        <form action={checkPoolIdentity}>
                          <input
                            type="hidden"
                            name="applicationId"
                            value={application.id}
                          />
                          <SubmitButton quiet>Check identity</SubmitButton>
                        </form>
                      ) : null}
                      {application &&
                      application.identity_checked_at &&
                      !application.panel_outcome &&
                      canPanel ? (
                        <form action={decidePoolApplication}>
                          <input
                            type="hidden"
                            name="applicationId"
                            value={application.id}
                          />
                          <input
                            type="hidden"
                            name="outcome"
                            value="approved"
                          />
                          <SubmitButton quiet>
                            Approve on the panel
                          </SubmitButton>
                        </form>
                      ) : null}
                      {application?.panel_outcome === "approved" &&
                      !row.onboarded_at &&
                      canPanel ? (
                        <form action={onboardPoolMember}>
                          <input type="hidden" name="poolId" value={row.id} />
                          <input
                            type="hidden"
                            name="contractRef"
                            value={`contract-${row.id.slice(0, 8)}`}
                          />
                          <input type="hidden" name="hours" value={4} />
                          <SubmitButton quiet>Onboard and sign</SubmitButton>
                        </form>
                      ) : null}
                      {row.status === "listed" && canPanel ? (
                        <form action={recordPoolProbation}>
                          <input type="hidden" name="poolId" value={row.id} />
                          <input
                            type="hidden"
                            name="eval"
                            value={row.eval_avg ?? 4}
                          />
                          <input type="hidden" name="passed" value="true" />
                          <SubmitButton quiet>Record probation</SubmitButton>
                        </form>
                      ) : null}
                      {row.status === "listed" &&
                      row.approved_until &&
                      new Date(row.approved_until) < new Date() &&
                      canPanel ? (
                        <form action={reapprovePoolMember}>
                          <input type="hidden" name="poolId" value={row.id} />
                          <SubmitButton quiet>Re-approve</SubmitButton>
                        </form>
                      ) : null}
                      {row.status !== "left" && canPanel ? (
                        <form action={removeFromPool}>
                          <input type="hidden" name="poolId" value={row.id} />
                          <input
                            type="hidden"
                            name="reason"
                            value="Below the minimum standard"
                          />
                          <SubmitButton quiet>Remove</SubmitButton>
                        </form>
                      ) : null}
                    </div>
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
        {rows.length === 0 ? (
          <p className="muted">The bench is empty.</p>
        ) : null}
      </Card>

      <Card title="Applications">
        <table>
          <thead>
            <tr>
              <th>Member</th>
              <th>Degree</th>
              <th>Years of practice</th>
              <th>Teaching experience</th>
              <th>Identity checked</th>
              <th>Panel</th>
            </tr>
          </thead>
          <tbody>
            {apps.map((app) => (
              <tr key={app.id}>
                <td className="mono small">{app.pool_member_id.slice(0, 8)}</td>
                <td>{app.highest_degree ?? "—"}</td>
                <td>{app.years_practice}</td>
                <td>{app.teaching_experience ? "Yes" : "No"}</td>
                <td className="small">
                  {app.identity_checked_at
                    ? formatDate(app.identity_checked_at)
                    : "Not yet"}
                </td>
                <td>
                  <Badge
                    tone={
                      app.panel_outcome === "approved"
                        ? "ok"
                        : app.panel_outcome
                          ? "danger"
                          : "warn"
                    }
                  >
                    {label(app.panel_outcome ?? "pending")}
                  </Badge>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        {apps.length === 0 ? (
          <p className="muted">No application is open.</p>
        ) : null}
      </Card>

      {canPanel ? (
        <Card title="Decision note">
          <form action={decidePoolApplication} className="grid">
            <Field
              label="Application"
              name="applicationId"
              required
              placeholder="application id"
            />
            <Field
              label="Outcome"
              name="outcome"
              options={[
                { value: "approved", label: "Approved" },
                { value: "rejected", label: "Rejected" },
              ]}
            />
            <label className="field">
              Courses they may teach
              <select name="courseIds" multiple size={4} required>
                {courseOptions.map((course) => (
                  <option key={course.value} value={course.value}>
                    {course.label}
                  </option>
                ))}
              </select>
            </label>
            <Field label="Note" name="note" placeholder="Panel note" />
            <SubmitButton>Record the decision</SubmitButton>
          </form>
        </Card>
      ) : null}
    </>
  );
}

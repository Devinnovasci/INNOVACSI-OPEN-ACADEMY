import { requireStaffSession } from "@innovasci/auth/server";
import {
  approveDemandCost,
  assignDelivery,
  assignMentor,
  confirmDelivery,
  generateDemandSheet,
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

type Delivery = {
  id: string;
  level_run_id: string;
  course_id: string;
  section_id: string | null;
  instructor_id: string;
  backup_instructor_id: string;
  status: string;
  hours_per_week: number;
};

type DemandRow = {
  run_id: string;
  course_id: string;
  sections: number;
  deliveries: number;
};

export default async function Staffing({
  searchParams,
}: {
  searchParams: { ok?: string; error?: string };
}) {
  const { client, roles } = await requireStaffSession();
  const isFinance = roles.some((role) =>
    ["FinanceOfficer", "SuperAdmin"].includes(role.role_type),
  );
  const canStaff = roles.some((role) =>
    ["ProgrammeLead", "AcademicDirector", "SuperAdmin"].includes(
      role.role_type,
    ),
  );

  const [sheets, deliveries, runs, courses, pool] = await Promise.all([
    client
      .schema("learning")
      .from("demand_sheets")
      .select("id, intake_id, rows, approved_cost_by, generated_at")
      .order("generated_at", { ascending: false })
      .limit(20),
    client
      .schema("learning")
      .from("deliveries")
      .select("*")
      .order("proposed_at", { ascending: false })
      .limit(100),
    client
      .schema("catalogue")
      .from("level_runs")
      .select("id, level, starts_on, run_status, cohort_id")
      .in("run_status", [
        "approved",
        "content_confirmed",
        "finance_cleared",
        "run_list_approved",
      ])
      .order("starts_on")
      .limit(50),
    client
      .schema("catalogue")
      .from("courses")
      .select("id, code, title")
      .order("code")
      .limit(200),
    client
      .schema("learning")
      .from("pool_members")
      .select("id, person_id, role, status")
      .in("status", ["listed", "probation"]),
  ]);

  const rows = (deliveries.data ?? []) as Delivery[];
  const sheetRows = (sheets.data ?? []) as {
    id: string;
    intake_id: string;
    rows: DemandRow[];
    approved_cost_by: string | null;
    generated_at: string;
  }[];
  const courseLabel = new Map(
    (courses.data ?? []).map((course) => [
      course.id as string,
      `${course.code as string} · ${course.title as string}`,
    ]),
  );
  const runLabel = new Map(
    (runs.data ?? []).map((run) => [
      run.id as string,
      `${label(run.level as string)} · ${formatDate(run.starts_on as string)}`,
    ]),
  );
  const instructors = (pool.data ?? []).filter(
    (member) => member.role === "instructor",
  );
  const mentors = (pool.data ?? []).filter(
    (member) => member.role === "mentor",
  );
  const instructorOptions = instructors.map((member) => ({
    value: member.person_id as string,
    label: member.person_id as string,
  }));

  return (
    <>
      <h1>Staffing</h1>
      <p className="lede">
        The demand sheet is calculated from the approved runs, courses and
        sections (D96). Nobody is assigned to a run that is not approved, beyond
        the sheet, or before onboarding; every delivery carries a named backup
        from the qualification list (D89).
      </p>

      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? (
        <Notice kind="error">{searchParams.error}</Notice>
      ) : null}

      <div className="stats">
        <Stat label="Deliveries" value={rows.length} />
        <Stat
          label="To confirm"
          value={rows.filter((row) => row.status === "accepted").length}
          alert={rows.some((row) => row.status === "accepted")}
        />
        <Stat
          label="Declined"
          value={rows.filter((row) => row.status === "declined").length}
        />
        <Stat label="Bench" value={instructors.length} />
      </div>

      <Card title="Demand sheets">
        <table>
          <thead>
            <tr>
              <th>Generated</th>
              <th>Runs</th>
              <th>Deliveries</th>
              <th>Cost approved</th>
              <th>Next step</th>
            </tr>
          </thead>
          <tbody>
            {sheetRows.map((sheet) => (
              <tr key={sheet.id}>
                <td className="small">{formatDate(sheet.generated_at)}</td>
                <td>{Array.isArray(sheet.rows) ? sheet.rows.length : 0}</td>
                <td>
                  {Array.isArray(sheet.rows)
                    ? sheet.rows.reduce(
                        (sum, row) => sum + Number(row.deliveries ?? 0),
                        0,
                      )
                    : 0}
                </td>
                <td>
                  {sheet.approved_cost_by ? (
                    <Badge tone="ok">Approved</Badge>
                  ) : (
                    <Badge tone="warn">Pending</Badge>
                  )}
                </td>
                <td>
                  {!sheet.approved_cost_by && isFinance ? (
                    <form action={approveDemandCost}>
                      <input type="hidden" name="sheetId" value={sheet.id} />
                      <input type="hidden" name="cost" value={0} />
                      <SubmitButton quiet>Approve the cost</SubmitButton>
                    </form>
                  ) : (
                    <span className="muted small">—</span>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        {sheetRows.length === 0 ? (
          <p className="muted">No demand sheet has been calculated yet.</p>
        ) : null}
        {canStaff ? (
          <form action={generateDemandSheet} className="grid">
            <Field
              label="Intake"
              name="intakeId"
              required
              placeholder="intake id"
            />
            <SubmitButton>Calculate the sheet</SubmitButton>
          </form>
        ) : null}
      </Card>

      <Card title="Deliveries">
        <table>
          <thead>
            <tr>
              <th>Run</th>
              <th>Course</th>
              <th>Instructor</th>
              <th>Backup</th>
              <th>Status</th>
              <th>Hours a week</th>
              <th>Next step</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((row) => (
              <tr key={row.id}>
                <td className="small">
                  {runLabel.get(row.level_run_id) ?? "—"}
                </td>
                <td className="small">
                  {courseLabel.get(row.course_id) ?? "—"}
                </td>
                <td className="mono small">{row.instructor_id.slice(0, 8)}</td>
                <td className="mono small">
                  {row.backup_instructor_id.slice(0, 8)}
                </td>
                <td>
                  <Badge
                    tone={
                      row.status === "confirmed"
                        ? "ok"
                        : row.status === "declined"
                          ? "danger"
                          : "warn"
                    }
                  >
                    {label(row.status)}
                  </Badge>
                </td>
                <td>{row.hours_per_week}</td>
                <td>
                  {row.status === "accepted" && canStaff ? (
                    <form action={confirmDelivery}>
                      <input type="hidden" name="deliveryId" value={row.id} />
                      <SubmitButton quiet>Confirm 7 days before</SubmitButton>
                    </form>
                  ) : (
                    <span className="muted small">—</span>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        {rows.length === 0 ? (
          <p className="muted">Nobody is assigned yet.</p>
        ) : null}
      </Card>

      {canStaff ? (
        <>
          <Card title="Assign a delivery">
            <form action={assignDelivery} className="grid">
              <Field
                label="Run"
                name="runId"
                options={(runs.data ?? []).map((run) => ({
                  value: run.id as string,
                  label: `${label(run.level as string)} · ${formatDate(run.starts_on as string)} · ${label(run.run_status as string)}`,
                }))}
                required
              />
              <Field
                label="Course"
                name="courseId"
                options={(courses.data ?? []).map((course) => ({
                  value: course.id as string,
                  label: `${course.code as string} · ${course.title as string}`,
                }))}
                required
              />
              <Field
                label="Section"
                name="sectionId"
                placeholder="section id (optional)"
              />
              <Field
                label="Instructor"
                name="instructorId"
                options={instructorOptions}
                required
              />
              <Field
                label="Named backup"
                name="backupId"
                options={instructorOptions}
                required
              />
              <Field
                label="Exception note"
                name="exceptionNote"
                placeholder="Only when an exception is approved"
              />
              <SubmitButton>Propose the delivery</SubmitButton>
            </form>
          </Card>

          <Card title="Mentor for a section">
            <form action={assignMentor} className="grid">
              <Field
                label="Section"
                name="sectionId"
                required
                placeholder="section id"
              />
              <Field
                label="Mentor"
                name="mentorId"
                options={mentors.map((member) => ({
                  value: member.person_id as string,
                  label: member.person_id as string,
                }))}
                required
              />
              <SubmitButton>Assign the mentor</SubmitButton>
            </form>
          </Card>
        </>
      ) : null}
    </>
  );
}

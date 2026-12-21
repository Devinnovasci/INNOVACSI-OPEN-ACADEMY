import { requireStaffSession } from "@innovasci/auth/server";
import {
  approveBuildBudget,
  approveScarcityPremium,
  commissionBuild,
  markBuildApproved,
  markBuildSubmitted,
  requestScarcityPremium,
  startBuild,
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

type Commission = {
  id: string;
  course_id: string;
  instructor_id: string;
  status: string;
  budget_amount: number | null;
  budget_approved_by: string | null;
  contract_ref: string | null;
  due_publish_by: string;
  scarcity_pct: number;
  scarcity_approved_by: string | null;
};

export default async function Commissions({
  searchParams,
}: {
  searchParams: { ok?: string; error?: string };
}) {
  const { client, roles } = await requireStaffSession();
  const isFinance = roles.some((role) =>
    ["FinanceOfficer", "SuperAdmin"].includes(role.role_type),
  );
  const canCommission = roles.some((role) =>
    [
      "ProgrammeLead",
      "CurriculumQualityLead",
      "AcademicDirector",
      "SuperAdmin",
    ].includes(role.role_type),
  );

  const [commissions, courses, pool, settings] = await Promise.all([
    client
      .schema("learning")
      .from("commissions")
      .select("*")
      .order("created_at", { ascending: false })
      .limit(100),
    client
      .schema("catalogue")
      .from("courses")
      .select("id, code, title, status")
      .order("code")
      .limit(200),
    client
      .schema("learning")
      .from("pool_members")
      .select("id, person_id, role, status, eval_avg, approved_until")
      .eq("role", "instructor")
      .order("created_at"),
    client
      .schema("core")
      .from("settings")
      .select("key, value")
      .like("key", "learning.%"),
  ]);

  const rows = (commissions.data ?? []) as Commission[];
  const fee = (settings.data ?? []).find(
    (row) => row.key === "learning.build_fee",
  )?.value;
  const courseLabel = new Map(
    (courses.data ?? []).map((course) => [
      course.id as string,
      `${course.code as string} · ${course.title as string}`,
    ]),
  );
  const bench = (pool.data ?? []).filter(
    (member) => member.status === "listed",
  );

  return (
    <>
      <h1>Build commissions</h1>
      <p className="lede">
        A course is built once, by one person, under a commission (D104). The
        commission needs no run approval, but the Finance Officer approves the
        budget and the contract is signed before work starts. The fee stands
        even if the first run is postponed.
      </p>

      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? (
        <Notice kind="error">{searchParams.error}</Notice>
      ) : null}

      <div className="stats">
        <Stat
          label="Build fee"
          value={fee ? `€${Number(fee).toLocaleString("en-GB")}` : "—"}
        />
        <Stat
          label="Building"
          value={rows.filter((row) => row.status === "building").length}
        />
        <Stat
          label="Awaiting budget"
          value={rows.filter((row) => !row.budget_approved_by).length}
          alert={rows.some((row) => !row.budget_approved_by)}
        />
        <Stat
          label="Awaiting contract"
          value={
            rows.filter((row) => row.budget_approved_by && !row.contract_ref)
              .length
          }
        />
      </div>

      <Card title="Commissions">
        <table>
          <thead>
            <tr>
              <th>Course</th>
              <th>Status</th>
              <th>Budget</th>
              <th>Contract</th>
              <th>Due to publish by</th>
              <th>Scarcity</th>
              <th>Next step</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((row) => (
              <tr key={row.id}>
                <td>{courseLabel.get(row.course_id) ?? row.course_id}</td>
                <td>
                  <Badge
                    tone={
                      row.status === "approved"
                        ? "ok"
                        : row.status === "building"
                          ? "warn"
                          : undefined
                    }
                  >
                    {label(row.status)}
                  </Badge>
                </td>
                <td>
                  {row.budget_amount
                    ? `€${Number(row.budget_amount).toLocaleString("en-GB")}`
                    : "—"}
                </td>
                <td className="mono small">{row.contract_ref ?? "—"}</td>
                <td className="small">{formatDate(row.due_publish_by)}</td>
                <td className="small">
                  {Number(row.scarcity_pct) > 0 ? (
                    <Badge tone={row.scarcity_approved_by ? "ok" : "warn"}>
                      {Number(row.scarcity_pct)}%
                    </Badge>
                  ) : (
                    "—"
                  )}
                </td>
                <td>
                  <div className="row">
                    {!row.budget_approved_by && isFinance ? (
                      <form action={approveBuildBudget}>
                        <input
                          type="hidden"
                          name="commissionId"
                          value={row.id}
                        />
                        <input
                          type="hidden"
                          name="amount"
                          value={fee ?? 50000}
                        />
                        <SubmitButton quiet>Approve budget</SubmitButton>
                      </form>
                    ) : null}
                    {row.budget_approved_by && !row.contract_ref ? (
                      <form action={startBuild}>
                        <input
                          type="hidden"
                          name="commissionId"
                          value={row.id}
                        />
                        <input
                          type="hidden"
                          name="contractRef"
                          value={`contract-${row.id.slice(0, 8)}`}
                        />
                        <SubmitButton quiet>Record the contract</SubmitButton>
                      </form>
                    ) : null}
                    {row.status === "building" ? (
                      <form action={markBuildSubmitted}>
                        <input
                          type="hidden"
                          name="commissionId"
                          value={row.id}
                        />
                        <SubmitButton quiet>Mark submitted</SubmitButton>
                      </form>
                    ) : null}
                    {row.status === "submitted" ? (
                      <form action={markBuildApproved}>
                        <input
                          type="hidden"
                          name="commissionId"
                          value={row.id}
                        />
                        <SubmitButton quiet>Approve the build</SubmitButton>
                      </form>
                    ) : null}
                    {Number(row.scarcity_pct) > 0 &&
                    !row.scarcity_approved_by &&
                    isFinance ? (
                      <form action={approveScarcityPremium}>
                        <input
                          type="hidden"
                          name="courseId"
                          value={row.course_id}
                        />
                        <SubmitButton quiet>Approve scarcity</SubmitButton>
                      </form>
                    ) : null}
                  </div>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        {rows.length === 0 ? (
          <p className="muted">No build is commissioned yet.</p>
        ) : null}
      </Card>

      {canCommission ? (
        <Card title="Commission a build">
          <p className="muted">
            Builds are commissioned in the order of their first run: a course
            whose run comes earlier is commissioned first (D104).
          </p>
          <form action={commissionBuild} className="grid">
            <Field
              label="Course"
              name="courseId"
              options={(courses.data ?? [])
                .filter((course) => course.status !== "published")
                .map((course) => ({
                  value: course.id as string,
                  label: `${course.code as string} · ${course.title as string}`,
                }))}
              required
            />
            <Field
              label="Instructor from the pool"
              name="instructorId"
              options={bench.map((member) => ({
                value: member.person_id as string,
                label: member.person_id as string,
              }))}
              required
            />
            <Field
              label="Due to publish by"
              name="duePublishBy"
              type="date"
              required
            />
            <SubmitButton>Commission</SubmitButton>
          </form>
        </Card>
      ) : null}

      {canCommission ? (
        <Card title="Scarcity premium">
          <p className="muted">
            At most 50%, and only with the Finance Officer&rsquo;s approval
            (§9).
          </p>
          <form action={requestScarcityPremium} className="grid">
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
              label="Premium %"
              name="pct"
              type="number"
              min="1"
              max="50"
              defaultValue={25}
              required
            />
            <SubmitButton>Request the premium</SubmitButton>
          </form>
        </Card>
      ) : null}
    </>
  );
}

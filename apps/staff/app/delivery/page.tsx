import { requireStaffSession } from "@innovasci/auth/server";
import { markSessionFailed, scheduleSessionReplacement } from "../actions";
import {
  Badge,
  Card,
  Field,
  Notice,
  Stat,
  SubmitButton,
} from "@/components/ui";
import { formatDateTime, label } from "@/lib/format";

export const dynamic = "force-dynamic";

type Session = {
  id: string;
  level_run_id: string;
  course_id: string;
  starts_at: string;
  ends_at: string;
  adapter: string;
  status: string;
  failure_reason: string | null;
  replacement_session_id: string | null;
  consent_notice_version: string;
};

export default async function Delivery({
  searchParams,
}: {
  searchParams: { ok?: string; error?: string };
}) {
  const { client, roles } = await requireStaffSession();
  const canRepair = roles.some((role) =>
    ["Instructor", "ProgrammeLead", "AcademicDirector", "SuperAdmin"].includes(
      role.role_type,
    ),
  );

  const [sessions, courses, settings] = await Promise.all([
    client
      .schema("learning")
      .from("live_sessions")
      .select("*")
      .order("starts_at", { ascending: false })
      .limit(100),
    client.schema("catalogue").from("courses").select("id, code"),
    client
      .schema("core")
      .from("settings")
      .select("key, value")
      .like("key", "learning.%"),
  ]);

  const rows = (sessions.data ?? []) as Session[];
  const code = new Map(
    (courses.data ?? []).map((course) => [
      course.id as string,
      course.code as string,
    ]),
  );
  const replacementDays = (settings.data ?? []).find(
    (row) => row.key === "learning.session_replacement_days",
  )?.value;

  return (
    <>
      <h1>Live delivery</h1>
      <p className="lede">
        A lost live session is re-held or replaced within {replacementDays ?? 7}{" "}
        days, with the outcome recorded (CF1). A recording may not capture a
        student&rsquo;s voice or video without consent (D71); attending with the
        camera off carries no penalty.
      </p>

      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? (
        <Notice kind="error">{searchParams.error}</Notice>
      ) : null}

      <div className="stats">
        <Stat
          label="Scheduled"
          value={rows.filter((row) => row.status === "scheduled").length}
        />
        <Stat
          label="Held"
          value={rows.filter((row) => row.status === "held").length}
        />
        <Stat
          label="Lost"
          value={rows.filter((row) => row.status === "failed").length}
          alert={rows.some(
            (row) => row.status === "failed" && !row.replacement_session_id,
          )}
        />
        <Stat
          label="Not replaced"
          value={
            rows.filter(
              (row) => row.status === "failed" && !row.replacement_session_id,
            ).length
          }
          alert={rows.some(
            (row) => row.status === "failed" && !row.replacement_session_id,
          )}
        />
      </div>

      <Card title="Sessions">
        <table>
          <thead>
            <tr>
              <th>Course</th>
              <th>Starts</th>
              <th>Adapter</th>
              <th>Status</th>
              <th>Replacement</th>
              <th>Consent notice</th>
              <th>Next step</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((row) => (
              <tr key={row.id}>
                <td className="mono small">{code.get(row.course_id) ?? "—"}</td>
                <td className="small">{formatDateTime(row.starts_at)}</td>
                <td className="small">{label(row.adapter)}</td>
                <td>
                  <Badge
                    tone={
                      row.status === "held"
                        ? "ok"
                        : row.status === "failed"
                          ? "danger"
                          : "warn"
                    }
                  >
                    {label(row.status)}
                  </Badge>
                </td>
                <td className="small">
                  {row.replacement_session_id ? "Scheduled" : "—"}
                </td>
                <td className="mono small">{row.consent_notice_version}</td>
                <td>
                  {row.status === "failed" &&
                  !row.replacement_session_id &&
                  canRepair ? (
                    <form action={scheduleSessionReplacement} className="row">
                      <input type="hidden" name="sessionId" value={row.id} />
                      <input type="hidden" name="minutes" value={90} />
                      <input type="datetime-local" name="startsAt" aria-label="New start time" required />
                      <SubmitButton quiet>Schedule replacement</SubmitButton>
                    </form>
                  ) : row.status === "scheduled" && canRepair ? (
                    <form action={markSessionFailed} className="row">
                      <input type="hidden" name="sessionId" value={row.id} />
                      <input
                        type="hidden"
                        name="reason"
                        value="The provider dropped the call"
                      />
                      <SubmitButton quiet>Mark lost</SubmitButton>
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
          <p className="muted">No live session is scheduled.</p>
        ) : null}
      </Card>

      <Card title="Replace a lost session">
        <form action={scheduleSessionReplacement} className="grid">
          <Field
            label="Lost session"
            name="sessionId"
            required
            placeholder="session id"
          />
          <Field
            label="New start"
            name="startsAt"
            type="datetime-local"
            required
          />
          <Field
            label="Minutes"
            name="minutes"
            type="number"
            min="15"
            defaultValue={90}
            required
          />
          <SubmitButton>Schedule the replacement</SubmitButton>
        </form>
      </Card>
    </>
  );
}

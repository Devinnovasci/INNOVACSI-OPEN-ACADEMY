import { requireStaffSession } from "@innovasci/auth/server";
import {
  acknowledgeReport,
  assignInvestigator,
  decideReport,
  raiseAnnouncement,
  recordInterimMeasure,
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

type Report = {
  id: string;
  post_id: string | null;
  reporter: string | null;
  confidential: boolean;
  detail: string | null;
  status: string;
  support_ack_at: string | null;
  investigator: string | null;
  accused: string | null;
  interim_measure: string | null;
  outcome: string | null;
  created_at: string;
};

export default async function Community({
  searchParams,
}: {
  searchParams: { ok?: string; error?: string };
}) {
  const { client, roles } = await requireStaffSession();
  const isSupport = roles.some((role) =>
    ["Support", "SuperAdmin"].includes(role.role_type),
  );
  const isLead = roles.some((role) =>
    ["ProgrammeLead", "AcademicDirector", "SuperAdmin"].includes(
      role.role_type,
    ),
  );

  const [reports, announcements, leads] = await Promise.all([
    client
      .schema("learning")
      .from("abuse_reports")
      .select("*")
      .order("created_at", { ascending: false })
      .limit(100),
    client
      .schema("learning")
      .from("announcements")
      .select("id, scope, severity, body, starts_at, ends_at")
      .order("starts_at", { ascending: false })
      .limit(20),
    client
      .schema("core")
      .from("role_assignments")
      .select("user_id, role_type, org_unit_id, status")
      .eq("role_type", "ProgrammeLead")
      .eq("status", "active"),
  ]);

  const rows = (reports.data ?? []) as Report[];

  return (
    <>
      <h1>Community and conduct</h1>
      <p className="lede">
        Support acknowledges a report within two working days and records an
        interim measure where needed. The Malpractice and Conduct Panel decides,
        and a Programme Lead from another Domain investigates a staff case; the
        accused has no access to the file (CF12).
      </p>

      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? (
        <Notice kind="error">{searchParams.error}</Notice>
      ) : null}

      <div className="stats">
        <Stat
          label="Open"
          value={rows.filter((row) => row.status === "open").length}
          alert={rows.some((row) => row.status === "open")}
        />
        <Stat
          label="Not acknowledged"
          value={rows.filter((row) => !row.support_ack_at).length}
          alert={rows.some((row) => !row.support_ack_at)}
        />
        <Stat
          label="Under investigation"
          value={rows.filter((row) => row.status === "investigating").length}
        />
        <Stat
          label="Decided"
          value={rows.filter((row) => row.status === "decided").length}
        />
      </div>

      <Card title="Reports">
        <table>
          <thead>
            <tr>
              <th>Received</th>
              <th>Detail</th>
              <th>Status</th>
              <th>Acknowledged</th>
              <th>Investigator</th>
              <th>Interim measure</th>
              <th>Next step</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((row) => (
              <tr key={row.id}>
                <td className="small">{formatDate(row.created_at)}</td>
                <td className="small">
                  {row.detail ?? "—"}{" "}
                  {row.confidential ? (
                    <Badge tone="warn">Confidential</Badge>
                  ) : null}
                </td>
                <td>
                  <Badge
                    tone={
                      row.status === "decided"
                        ? "ok"
                        : row.status === "open"
                          ? "danger"
                          : "warn"
                    }
                  >
                    {label(row.status)}
                  </Badge>
                </td>
                <td className="small">
                  {row.support_ack_at
                    ? formatDate(row.support_ack_at)
                    : "Not yet"}
                </td>
                <td className="mono small">
                  {row.investigator ? row.investigator.slice(0, 8) : "—"}
                </td>
                <td className="small">{row.interim_measure ?? "—"}</td>
                <td>
                  <div className="row">
                    {!row.support_ack_at && isSupport ? (
                      <form action={acknowledgeReport}>
                        <input type="hidden" name="reportId" value={row.id} />
                        <SubmitButton quiet>Acknowledge</SubmitButton>
                      </form>
                    ) : null}
                    {row.support_ack_at && !row.investigator && isLead ? (
                      <form action={assignInvestigator} className="row">
                        <input type="hidden" name="reportId" value={row.id} />
                        <select name="investigatorId" aria-label="Investigator" required>
                          {(leads.data ?? []).map((lead) => (
                            <option
                              key={lead.user_id as string}
                              value={lead.user_id as string}
                            >
                              {(lead.user_id as string).slice(0, 8)}
                            </option>
                          ))}
                        </select>
                        <SubmitButton quiet>Assign investigator</SubmitButton>
                      </form>
                    ) : null}
                    {row.support_ack_at && !row.interim_measure && isSupport ? (
                      <form action={recordInterimMeasure} className="row">
                        <input type="hidden" name="reportId" value={row.id} />
                        <input
                          type="hidden"
                          name="measure"
                          value="The post is hidden pending the panel"
                        />
                        <SubmitButton quiet>
                          Record interim measure
                        </SubmitButton>
                      </form>
                    ) : null}
                    {row.investigator && row.status !== "decided" && isLead ? (
                      <form action={decideReport} className="row">
                        <input type="hidden" name="reportId" value={row.id} />
                        <input type="hidden" name="upheld" value="true" />
                        <input
                          type="hidden"
                          name="outcome"
                          value="Upheld: the post is removed"
                        />
                        <SubmitButton quiet>Decide (upheld)</SubmitButton>
                      </form>
                    ) : null}
                  </div>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        {rows.length === 0 ? <p className="muted">No report is open.</p> : null}
      </Card>

      <Card title="Announcements">
        <table>
          <thead>
            <tr>
              <th>Raised</th>
              <th>Scope</th>
              <th>Severity</th>
              <th>Body</th>
            </tr>
          </thead>
          <tbody>
            {(announcements.data ?? []).map((row) => (
              <tr key={row.id as string}>
                <td className="small">{formatDate(row.starts_at as string)}</td>
                <td className="small">{label(row.scope as string)}</td>
                <td>
                  <Badge
                    tone={
                      row.severity === "critical"
                        ? "danger"
                        : row.severity === "warning"
                          ? "warn"
                          : undefined
                    }
                  >
                    {label(row.severity as string)}
                  </Badge>
                </td>
                <td className="small">{row.body as string}</td>
              </tr>
            ))}
          </tbody>
        </table>
        {isLead ? (
          <form action={raiseAnnouncement} className="grid">
            <Field
              label="Scope"
              name="scope"
              options={[
                { value: "academy", label: "The whole Academy" },
                { value: "domain", label: "A Domain" },
                { value: "run", label: "One run" },
              ]}
            />
            <Field
              label="Severity"
              name="severity"
              options={[
                { value: "info", label: "Information" },
                { value: "warning", label: "Warning" },
                { value: "critical", label: "Critical" },
              ]}
            />
            <Field
              label="Run"
              name="runId"
              placeholder="run id (for a run announcement)"
            />
            <Field label="Body" name="body" required />
            <SubmitButton>Raise the announcement</SubmitButton>
          </form>
        ) : null}
      </Card>
    </>
  );
}

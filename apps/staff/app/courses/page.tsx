import { requireStaffSession } from "@innovasci/auth/server";
import {
  addCourseErratum,
  addCourseLicence,
  addCourseModule,
  addLessonMedia,
  approveCourseVersion,
  createCourseVersion,
  directorApproveCourseVersion,
  publishCourseVersion,
  recordLinkCheck,
  recordWeakComputerTest,
  retireCourseVersion,
  reviewCourseVersion,
  submitCourseVersion,
} from "../actions";
import {
  Badge,
  Card,
  Field,
  Notice,
  Stat,
  SubmitButton,
} from "@/components/ui";
import { label } from "@/lib/format";

export const dynamic = "force-dynamic";

type Status = {
  course_id: string;
  code: string;
  title: string;
  catalogue_status: string;
  version_id: string | null;
  version_no: number | null;
  state: string | null;
  course_hours: number | null;
  weak_computer_test: string | null;
  readings: number;
  paywalled_readings: number;
  broken_links: number;
  modules: number;
  lessons: number;
  commission_status: string | null;
};

export default async function Courses({
  searchParams,
}: {
  searchParams: { ok?: string; error?: string };
}) {
  const { client, roles } = await requireStaffSession();
  const canAuthor = roles.some((role) =>
    [
      "Instructor",
      "ProgrammeLead",
      "CurriculumQualityLead",
      "AcademicDirector",
      "SuperAdmin",
    ].includes(role.role_type),
  );
  const canPublish = roles.some((role) =>
    ["CurriculumQualityLead", "AcademicDirector", "SuperAdmin"].includes(
      role.role_type,
    ),
  );

  const [status, versions, courses] = await Promise.all([
    client.schema("learning").from("v_course_status").select("*").order("code"),
    client
      .schema("learning")
      .from("course_versions")
      .select("id, course_id, version_no, state, course_hours")
      .order("created_at", { ascending: false })
      .limit(50),
    client
      .schema("catalogue")
      .from("courses")
      .select("id, code, title, status")
      .order("code")
      .limit(200),
  ]);

  const rows = (status.data ?? []) as Status[];
  const versions_ = versions.data ?? [];
  const code = new Map(
    (courses.data ?? []).map((course) => [
      course.id as string,
      course.code as string,
    ]),
  );

  return (
    <>
      <h1>Courses</h1>
      <p className="lede">
        A course is authored once and published once (D59). Publishing needs the
        quality review, the Programme Lead and the Academic Director; the
        weak-computer test and open-access readings must pass first (D107).
      </p>

      {searchParams.ok ? <Notice kind="ok">{searchParams.ok}</Notice> : null}
      {searchParams.error ? (
        <Notice kind="error">{searchParams.error}</Notice>
      ) : null}

      <div className="stats">
        <Stat
          label="Published"
          value={rows.filter((row) => row.state === "published").length}
        />
        <Stat
          label="Paywalled readings"
          value={rows.reduce((sum, row) => sum + row.paywalled_readings, 0)}
          alert={rows.some((row) => row.paywalled_readings > 0)}
        />
        <Stat
          label="Broken links"
          value={rows.reduce((sum, row) => sum + row.broken_links, 0)}
          alert={rows.some((row) => row.broken_links > 0)}
        />
        <Stat
          label="Weak-computer test failed"
          value={rows.filter((row) => row.weak_computer_test === "fail").length}
          alert={rows.some((row) => row.weak_computer_test === "fail")}
        />
      </div>

      <Card title="Published courses">
        <table>
          <thead>
            <tr>
              <th>Course</th>
              <th>State</th>
              <th>Hours</th>
              <th>Modules</th>
              <th>Lessons</th>
              <th>Readings</th>
              <th>Weak-computer test</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((row) => (
              <tr key={row.course_id}>
                <td>
                  <span className="mono">{row.code}</span> {row.title}
                </td>
                <td>
                  <Badge tone={row.state === "published" ? "ok" : undefined}>
                    {label(row.state ?? row.catalogue_status)}
                  </Badge>
                </td>
                <td>{row.course_hours ?? "—"}</td>
                <td>{row.modules}</td>
                <td>{row.lessons}</td>
                <td
                  className={
                    row.paywalled_readings > 0 ? "small" : "small muted"
                  }
                >
                  {row.readings} ({row.paywalled_readings} paywalled)
                </td>
                <td>
                  <Badge
                    tone={
                      row.weak_computer_test === "pass"
                        ? "ok"
                        : row.weak_computer_test === "fail"
                          ? "danger"
                          : "warn"
                    }
                  >
                    {label(row.weak_computer_test ?? "not run")}
                  </Badge>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        {rows.length === 0 ? (
          <p className="muted">No course has been published yet.</p>
        ) : null}
      </Card>

      <Card title="Versions">
        <table>
          <thead>
            <tr>
              <th>Course</th>
              <th>Version</th>
              <th>State</th>
              <th>Hours</th>
              <th>Next step</th>
            </tr>
          </thead>
          <tbody>
            {versions_.map((version) => {
              const state = version.state as string;
              return (
                <tr key={version.id as string}>
                  <td className="mono">
                    {code.get(version.course_id as string) ?? "—"}
                  </td>
                  <td>v{version.version_no as number}</td>
                  <td>
                    <Badge>{label(state)}</Badge>
                  </td>
                  <td>{version.course_hours as number}</td>
                  <td>
                    <div className="row">
                      {state === "draft" && canAuthor ? (
                        <form action={submitCourseVersion}>
                          <input
                            type="hidden"
                            name="versionId"
                            value={version.id as string}
                          />
                          <SubmitButton quiet>Submit for review</SubmitButton>
                        </form>
                      ) : null}
                      {state === "submitted" && canPublish ? (
                        <form action={reviewCourseVersion}>
                          <input
                            type="hidden"
                            name="versionId"
                            value={version.id as string}
                          />
                          <input type="hidden" name="outcome" value="passed" />
                          <SubmitButton quiet>Pass the review</SubmitButton>
                        </form>
                      ) : null}
                      {state === "quality_passed" ? (
                        <form action={approveCourseVersion}>
                          <input
                            type="hidden"
                            name="versionId"
                            value={version.id as string}
                          />
                          <SubmitButton quiet>
                            Programme Lead approves
                          </SubmitButton>
                        </form>
                      ) : null}
                      {state === "lead_approved" ? (
                        <form action={directorApproveCourseVersion}>
                          <input
                            type="hidden"
                            name="versionId"
                            value={version.id as string}
                          />
                          <SubmitButton quiet>
                            Academic Director approves
                          </SubmitButton>
                        </form>
                      ) : null}
                      {state === "director_approved" && canPublish ? (
                        <form action={publishCourseVersion}>
                          <input
                            type="hidden"
                            name="versionId"
                            value={version.id as string}
                          />
                          <SubmitButton quiet>Publish</SubmitButton>
                        </form>
                      ) : null}
                      {state === "published" && canPublish ? (
                        <form action={retireCourseVersion}>
                          <input
                            type="hidden"
                            name="versionId"
                            value={version.id as string}
                          />
                          <input
                            type="hidden"
                            name="reason"
                            value="Superseded by a new version"
                          />
                          <SubmitButton quiet>Retire</SubmitButton>
                        </form>
                      ) : null}
                    </div>
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
        {versions_.length === 0 ? (
          <p className="muted">No version has been opened yet.</p>
        ) : null}
      </Card>

      {canAuthor ? (
        <>
          <Card title="Open a version">
            <form action={createCourseVersion} className="grid">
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
                label="Course hours"
                name="hours"
                type="number"
                min="1"
                defaultValue={20}
                required
              />
              <SubmitButton>Open a draft</SubmitButton>
            </form>
          </Card>

          <Card title="Add a module">
            <form action={addCourseModule} className="grid">
              <Field
                label="Version"
                name="versionId"
                required
                placeholder="version id"
              />
              <Field
                label="Ordinal"
                name="ordinal"
                type="number"
                min="1"
                defaultValue={1}
                required
              />
              <Field label="Title" name="title" required />
              <SubmitButton>Add module</SubmitButton>
            </form>
          </Card>

          <Card title="Captions and transcript">
            <p className="muted">
              Every recorded lesson needs captions and a transcript reviewed by
              its instructor before the course can be submitted (CF13).
            </p>
            <form action={addLessonMedia} className="grid">
              <Field
                label="Lesson"
                name="lessonId"
                required
                placeholder="lesson id"
              />
              <Field label="Captions reference" name="captionsRef" required />
              <Field
                label="Transcript reference"
                name="transcriptRef"
                required
              />
              <SubmitButton>Record media</SubmitButton>
            </form>
          </Card>

          <Card title="Readings and licences">
            <form action={addCourseLicence} className="grid">
              <Field
                label="Version"
                name="versionId"
                required
                placeholder="version id"
              />
              <Field
                label="Item type"
                name="itemType"
                options={[
                  { value: "reading", label: "Reading" },
                  { value: "software", label: "Software" },
                  { value: "dataset", label: "Dataset" },
                  { value: "figure", label: "Figure" },
                ]}
              />
              <Field label="Item reference" name="itemRef" required />
              <Field
                label="Licence"
                name="licence"
                defaultValue="CC BY 4.0"
                required
              />
              <label className="check">
                <input type="checkbox" name="openAccess" defaultChecked /> Open
                access
              </label>
              <SubmitButton>Record licence</SubmitButton>
            </form>
          </Card>

          <Card title="Weak-computer test">
            <form action={recordWeakComputerTest} className="grid">
              <Field
                label="Version"
                name="versionId"
                required
                placeholder="version id"
              />
              <Field
                label="Result"
                name="result"
                options={[
                  { value: "pass", label: "Pass" },
                  { value: "fail", label: "Fail" },
                ]}
              />
              <Field
                label="Notes"
                name="notes"
                placeholder="Ran on the reduced compute pack"
              />
              <SubmitButton>Record the test</SubmitButton>
            </form>
          </Card>
        </>
      ) : null}

      <Card title="Errata and links">
        <div className="grid">
          <form action={addCourseErratum} className="grid">
            <Field
              label="Version"
              name="versionId"
              required
              placeholder="version id"
            />
            <Field label="Erratum" name="description" required />
            <label className="check">
              <input type="checkbox" name="assessedChange" /> This changes the
              assessment
            </label>
            <SubmitButton>Record erratum</SubmitButton>
          </form>
          <form action={recordLinkCheck} className="grid">
            <Field
              label="Version"
              name="versionId"
              required
              placeholder="version id"
            />
            <Field label="URL" name="url" required placeholder="https://…" />
            <Field
              label="Result"
              name="ok"
              options={[
                { value: "true", label: "Reachable" },
                { value: "false", label: "Broken" },
              ]}
            />
            <SubmitButton>Record link check</SubmitButton>
          </form>
        </div>
      </Card>
    </>
  );
}

"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { createServerSupabase } from "@innovasci/auth/server";
import { factorResetRequestSchema, panelSchema } from "@innovasci/schema-types";

function back(
  path: string,
  message: string,
  kind: "ok" | "error" = "ok",
): never {
  redirect(`${path}?${kind}=${encodeURIComponent(message)}`);
}

function errorMessage(
  error: { message?: string; details?: string; hint?: string } | null,
): string {
  if (!error) return "Unknown error";
  return [error.message, error.details].filter(Boolean).join(" — ");
}

/** Reads the caller's own profile and roles so an action can refuse early with a clear message. */
async function context() {
  const client = createServerSupabase();
  const { data: auth } = await client.auth.getUser();
  if (!auth.user) redirect("/sign-in");

  const { data: roles } = await client.schema("core").rpc("current_roles");
  const roleTypes = (roles ?? []).map(
    (r: { role_type: string }) => r.role_type,
  );
  return { client, user: auth.user, roles: roleTypes as string[] };
}

function has(roles: string[], ...needed: string[]): boolean {
  return needed.some((role) => roles.includes(role));
}

// Sign-in ---------------------------------------------------------------------------

export async function signIn(formData: FormData) {
  const client = createServerSupabase();
  const email = String(formData.get("email") ?? "").trim();
  const password = String(formData.get("password") ?? "");

  const { error } = await client.auth.signInWithPassword({ email, password });
  if (error) back("/sign-in", error.message, "error");

  const { data: assurance } =
    await client.auth.mfa.getAuthenticatorAssuranceLevel();
  if (assurance?.nextLevel === "aal2") redirect("/sign-in/mfa");
  redirect("/");
}

export async function signOut() {
  const client = createServerSupabase();
  await client.auth.signOut();
  redirect("/sign-in");
}

// Accounts --------------------------------------------------------------------------

export async function inviteStaff(formData: FormData) {
  const { client, roles } = await context();
  if (!has(roles, "SuperAdmin"))
    back("/accounts", "Only the Super Admin invites staff", "error");

  const payload = {
    email: String(formData.get("email") ?? ""),
    displayName: String(formData.get("displayName") ?? ""),
    roleType: String(formData.get("roleType") ?? ""),
    orgUnitType: String(formData.get("orgUnitType") ?? ""),
    orgUnitId: String(formData.get("orgUnitId") ?? ""),
    scopeEndDate: String(formData.get("scopeEndDate") ?? ""),
    reason: String(formData.get("reason") ?? ""),
  };

  const { data, error } = await client.functions.invoke("staff-invite", {
    body: payload,
  });
  if (error) back("/accounts", errorMessage(error), "error");
  if (data?.error) back("/accounts", String(data.error), "error");

  revalidatePath("/accounts");
  back(
    "/accounts",
    `Invitation sent to ${payload.email}. They enrol a second factor before the account activates.`,
  );
}

export async function assignRole(formData: FormData) {
  const { client, roles } = await context();
  if (!has(roles, "SuperAdmin"))
    back("/accounts", "Only the Super Admin assigns a role", "error");

  const start = String(formData.get("scopeStartDate") ?? "");
  const end = String(formData.get("scopeEndDate") ?? "");
  const args: Record<string, unknown> = {
    p_user_id: String(formData.get("userId") ?? ""),
    p_role_type: String(formData.get("roleType") ?? ""),
    p_org_unit_type: String(formData.get("orgUnitType") ?? ""),
    p_org_unit_id: String(formData.get("orgUnitId") ?? ""),
    p_reason: String(formData.get("reason") ?? "") || null,
  };
  // Omitted rather than null: the function default is today, and the column is NOT NULL.
  if (start) args.p_scope_start_date = start;
  if (end) args.p_scope_end_date = end;

  const { error } = await client.schema("core").rpc("assign_role", args);
  if (error) back("/accounts", errorMessage(error), "error");

  revalidatePath("/accounts");
  back("/accounts", "Role assigned. The change is audit-logged.");
}

export async function revokeRole(formData: FormData) {
  const { client, roles } = await context();
  if (!has(roles, "SuperAdmin"))
    back("/accounts", "Only the Super Admin revokes a role", "error");

  const { error } = await client.schema("core").rpc("revoke_role", {
    p_assignment_id: String(formData.get("assignmentId") ?? ""),
    p_reason: String(formData.get("reason") ?? "") || null,
  });
  if (error) back("/accounts", errorMessage(error), "error");

  revalidatePath("/accounts");
  back("/accounts", "Role revoked.");
}

// Governance: panels, recusal, delegation -------------------------------------------

export async function createPanel(formData: FormData) {
  const { client, roles } = await context();
  if (!has(roles, "AcademicDirector", "SuperAdmin")) {
    back("/governance", "Only the Academic Director creates a panel", "error");
  }

  const parsed = panelSchema.safeParse({
    panelType: String(formData.get("panelType") ?? ""),
    caseRef: String(formData.get("caseRef") ?? ""),
    chairId: String(formData.get("chairId") ?? ""),
    memberIds: [
      String(formData.get("member1") ?? ""),
      String(formData.get("member2") ?? ""),
    ],
  });
  if (!parsed.success)
    back(
      "/governance",
      parsed.error.issues[0]?.message ?? "Check the panel details",
      "error",
    );

  const { error } = await client.schema("core").rpc("create_panel", {
    p_panel_type: parsed.data.panelType,
    p_case_ref: parsed.data.caseRef,
    p_chair: parsed.data.chairId,
    p_members: parsed.data.memberIds,
  });
  if (error) back("/governance", errorMessage(error), "error");

  revalidatePath("/governance");
  back("/governance", "Panel created.");
}

export async function declareRecusal(formData: FormData) {
  const { client } = await context();
  const { error } = await client.schema("core").rpc("declare_recusal", {
    p_case_ref: String(formData.get("caseRef") ?? ""),
    p_reason: String(formData.get("reason") ?? "personal_interest"),
    p_user: String(formData.get("userId") ?? "") || null,
  });
  if (error) back("/governance", errorMessage(error), "error");

  revalidatePath("/governance");
  back("/governance", "Recusal recorded. That person cannot sit on the panel.");
}

export async function decidePanel(formData: FormData) {
  const { client } = await context();
  const { error } = await client.schema("core").rpc("decide_panel", {
    p_panel_id: String(formData.get("panelId") ?? ""),
    p_outcome: String(formData.get("outcome") ?? ""),
    p_notes: String(formData.get("notes") ?? "") || null,
  });
  if (error) back("/governance", errorMessage(error), "error");

  revalidatePath("/governance");
  back("/governance", "Decision recorded and audit-logged.");
}

export async function createDelegation(formData: FormData) {
  const { client, roles } = await context();
  if (!has(roles, "AcademicDirector"))
    back("/governance", "Only the Academic Director delegates", "error");

  const { error } = await client.schema("core").rpc("create_delegation", {
    p_decision_type: String(formData.get("decisionType") ?? ""),
    p_to_user: String(formData.get("toUser") ?? ""),
    p_starts_on: String(formData.get("startsOn") ?? ""),
    p_ends_on: String(formData.get("endsOn") ?? ""),
    p_reason: String(formData.get("reason") ?? ""),
  });
  if (error) back("/governance", errorMessage(error), "error");

  revalidatePath("/governance");
  back("/governance", "Delegation recorded.");
}

export async function endDelegation(formData: FormData) {
  const { client } = await context();
  const { error } = await client.schema("core").rpc("end_delegation", {
    p_delegation_id: String(formData.get("delegationId") ?? ""),
    p_reason: String(formData.get("reason") ?? "ended"),
  });
  if (error) back("/governance", errorMessage(error), "error");

  revalidatePath("/governance");
  back("/governance", "Delegation ended.");
}

// Backups, acting cover and on-call -------------------------------------------------

export async function setRoleBackup(formData: FormData) {
  const { client, roles } = await context();
  if (!has(roles, "SuperAdmin"))
    back("/backups", "Only the Super Admin records a backup", "error");

  const { error } = await client.schema("core").rpc("set_role_backup", {
    p_role_type: String(formData.get("roleType") ?? ""),
    p_org_unit_type: String(formData.get("orgUnitType") ?? ""),
    p_org_unit_id: String(formData.get("orgUnitId") ?? ""),
    p_primary_user: String(formData.get("primaryUser") ?? ""),
    p_backup_user: String(formData.get("backupUser") ?? ""),
  });
  if (error) back("/backups", errorMessage(error), "error");

  revalidatePath("/backups");
  back("/backups", "Backup holder recorded.");
}

export async function startActing(formData: FormData) {
  const { client, roles } = await context();
  const roleType = String(formData.get("roleType") ?? "");
  const allowed =
    roleType === "SuperAdmin"
      ? has(roles, "SystemAdmin")
      : has(roles, "SuperAdmin");
  if (!allowed)
    back(
      "/backups",
      "That acting assignment is issued by another role (D101)",
      "error",
    );

  const { error } = await client.schema("core").rpc("start_acting", {
    p_backup_user: String(formData.get("backupUser") ?? ""),
    p_role_type: roleType,
    p_org_unit_type: String(formData.get("orgUnitType") ?? ""),
    p_org_unit_id: String(formData.get("orgUnitId") ?? ""),
    p_starts_on: String(formData.get("startsOn") ?? ""),
    p_ends_on: String(formData.get("endsOn") ?? ""),
    p_reason: String(formData.get("reason") ?? ""),
    p_approval_ref: String(formData.get("approvalRef") ?? "") || null,
  });
  if (error) back("/backups", errorMessage(error), "error");

  revalidatePath("/backups");
  back(
    "/backups",
    "Acting cover issued and logged with its start, end and reason.",
  );
}

export async function endActing(formData: FormData) {
  const { client } = await context();
  const { error } = await client.schema("core").rpc("end_acting", {
    p_assignment_id: String(formData.get("assignmentId") ?? ""),
    p_reason: String(formData.get("reason") ?? "returned"),
  });
  if (error) back("/backups", errorMessage(error), "error");

  revalidatePath("/backups");
  back("/backups", "Acting cover ended.");
}

export async function setOnCall(formData: FormData) {
  const { client } = await context();
  const { error } = await client.schema("core").rpc("set_on_call", {
    p_starts_at: String(formData.get("startsAt") ?? ""),
    p_ends_at: String(formData.get("endsAt") ?? ""),
    p_primary_user: String(formData.get("primaryUser") ?? ""),
    p_backup_user: String(formData.get("backupUser") ?? ""),
  });
  if (error) back("/backups", errorMessage(error), "error");

  revalidatePath("/backups");
  back("/backups", "On-call rota updated.");
}

// Capacity ---------------------------------------------------------------------------

export async function recordCapacity(formData: FormData) {
  const { client } = await context();
  const { error } = await client.schema("core").rpc("evaluate_capacity", {
    p_role_type: String(formData.get("roleType") ?? ""),
    p_measure_key: String(formData.get("measureKey") ?? ""),
    p_value: Number(formData.get("value") ?? 0),
    p_intake_ref: String(formData.get("intakeRef") ?? "") || null,
    p_notes: String(formData.get("notes") ?? "") || null,
  });
  if (error) back("/capacity", errorMessage(error), "error");

  revalidatePath("/capacity");
  back(
    "/capacity",
    "Measure recorded. A met trigger raises the tasks for the Academic Director and the Finance Officer.",
  );
}

// Settings ---------------------------------------------------------------------------

export async function updateSetting(formData: FormData) {
  const { client } = await context();
  const raw = String(formData.get("value") ?? "").trim();
  let value: unknown = raw;
  if (raw === "true" || raw === "false") value = raw === "true";
  else if (raw !== "" && !Number.isNaN(Number(raw))) value = Number(raw);

  const { error } = await client.schema("core").rpc("set_setting", {
    p_key: String(formData.get("key") ?? ""),
    p_value: value,
    p_reason: String(formData.get("reason") ?? "") || null,
  });
  if (error) back("/settings", errorMessage(error), "error");

  revalidatePath("/settings");
  back(
    "/settings",
    "Setting updated. It takes effect at once, without a deployment.",
  );
}

// Student recovery --------------------------------------------------------------------

export async function requestFactorReset(formData: FormData) {
  const { client } = await context();
  const parsed = factorResetRequestSchema.safeParse({
    subjectUserId: String(formData.get("subjectUserId") ?? ""),
    identityCheck: String(formData.get("identityCheck") ?? "video"),
    note: String(formData.get("note") ?? ""),
  });
  if (!parsed.success)
    back(
      "/recovery",
      parsed.error.issues[0]?.message ?? "Check the details",
      "error",
    );

  const { error } = await client.schema("core").rpc("request_factor_reset", {
    p_subject_user: parsed.data.subjectUserId,
    p_identity_check: parsed.data.identityCheck,
    p_note: parsed.data.note || null,
  });
  if (error) back("/recovery", errorMessage(error), "error");

  revalidatePath("/recovery");
  back(
    "/recovery",
    "Identity check recorded. A second Support officer must approve the reset.",
  );
}

export async function approveFactorReset(formData: FormData) {
  const { client } = await context();
  const { error } = await client.schema("core").rpc("approve_factor_reset", {
    p_reset_id: String(formData.get("resetId") ?? ""),
    p_note: String(formData.get("note") ?? "") || null,
  });
  if (error) back("/recovery", errorMessage(error), "error");

  revalidatePath("/recovery");
  back(
    "/recovery",
    "Reset approved. The student re-enrols a factor at next sign-in.",
  );
}

export async function refuseFactorReset(formData: FormData) {
  const { client } = await context();
  const { error } = await client.schema("core").rpc("refuse_factor_reset", {
    p_reset_id: String(formData.get("resetId") ?? ""),
    p_note: String(formData.get("note") ?? "refused"),
  });
  if (error) back("/recovery", errorMessage(error), "error");

  revalidatePath("/recovery");
  back("/recovery", "Reset refused and logged.");
}

// Programmes, intakes and level runs (Sub-Master B) ---------------------------------

function optional(formData: FormData, key: string): string | null {
  const value = String(formData.get(key) ?? "").trim();
  return value === "" ? null : value;
}

export async function setFamilyStatus(formData: FormData) {
  const { client } = await context();
  const { error } = await client.schema("catalogue").rpc("set_family_status", {
    p_family: String(formData.get("familyId")),
    p_status: String(formData.get("status")),
    p_reason: optional(formData, "reason"),
  });
  if (error) back("/programmes", errorMessage(error), "error");
  revalidatePath("/programmes");
  back("/programmes", "Family status recorded.");
}

export async function createIntake(formData: FormData) {
  const { client } = await context();
  const { error } = await client.schema("catalogue").rpc("create_intake", {
    p_year: Number(formData.get("year")),
    p_kind: String(formData.get("kind")),
    p_start_monday: String(formData.get("startMonday")),
  });
  if (error) back("/intakes", errorMessage(error), "error");
  revalidatePath("/intakes");
  back("/intakes", "Intake planned with its derived dates.");
}

export async function recordRunCheck(formData: FormData) {
  const { client } = await context();
  const { error } = await client.schema("catalogue").rpc("record_run_check", {
    p_run: String(formData.get("runId")),
    p_content_ok: formData.get("contentOk") === "on",
    p_staff_ok: formData.get("staffOk") === "on",
    p_margin_ok: formData.get("marginOk") === "on",
  });
  if (error) back("/run-list", errorMessage(error), "error");
  revalidatePath("/run-list");
  back("/run-list", "Run check recorded.");
}

export async function approveRunList(formData: FormData) {
  const { client } = await context();
  const { error } = await client.schema("catalogue").rpc("approve_run_list", {
    p_list: String(formData.get("listId")),
    p_notes: optional(formData, "notes"),
  });
  if (error) back("/run-list", errorMessage(error), "error");
  revalidatePath("/run-list");
  back("/run-list", "Run list approved.");
}

export async function startConsolidation(formData: FormData) {
  const { client } = await context();
  const { error } = await client
    .schema("catalogue")
    .rpc("start_consolidation_round", {
      p_intake: String(formData.get("intakeId")),
    });
  if (error) back("/run-list", errorMessage(error), "error");
  revalidatePath("/run-list");
  back("/run-list", "Consolidation round decided.");
}

export async function answerMoveOffer(formData: FormData) {
  const { client } = await context();
  const { error } = await client.schema("catalogue").rpc("answer_move_offer", {
    p_offer: String(formData.get("offerId")),
    p_answer: String(formData.get("answer")),
    p_note: optional(formData, "note"),
  });
  if (error) back("/run-list", errorMessage(error), "error");
  revalidatePath("/run-list");
  back("/run-list", "The student's answer is recorded.");
}

// Admissions ------------------------------------------------------------------------

function admissionPath(formData: FormData): string {
  const id = String(formData.get("applicationId") ?? "");
  return id ? `/admissions/${id}` : "/admissions";
}

export async function verifyDocument(formData: FormData) {
  const { client } = await context();
  const { error } = await client
    .schema("admissions")
    .rpc("record_verification", {
      p_document: String(formData.get("documentId")),
      p_status: String(formData.get("outcome")),
      p_notes: optional(formData, "notes"),
    });
  const path = admissionPath(formData);
  if (error) back(path, errorMessage(error), "error");
  revalidatePath(path);
  back(path, "The document is verified.");
}

export async function decideApplication(formData: FormData) {
  const { client } = await context();
  const { data, error } = await client
    .schema("admissions")
    .rpc("decide_application", {
      p_application: String(formData.get("applicationId")),
      p_decision: String(formData.get("decision")),
      p_notes: optional(formData, "notes"),
    });
  const path = admissionPath(formData);
  if (error) back(path, errorMessage(error), "error");
  revalidatePath(path);
  back(
    path,
    data === "waitlisted"
      ? "The run is full, so the applicant is on the waitlist in the order decided."
      : `The application is ${String(data).replaceAll("_", " ")}.`,
  );
}

export async function signOffDirectEntry(formData: FormData) {
  const { client } = await context();
  const { error } = await client
    .schema("admissions")
    .rpc("sign_off_direct_entry", {
      p_application: String(formData.get("applicationId")),
      p_decision: String(formData.get("decision")),
      p_notes: optional(formData, "notes"),
    });
  const path = admissionPath(formData);
  if (error) back(path, errorMessage(error), "error");
  revalidatePath(path);
  back(path, "The sign-off is recorded against the applicant.");
}

export async function sendOffer(formData: FormData) {
  const { client } = await context();
  const { error } = await client.schema("admissions").rpc("send_offer", {
    p_application: String(formData.get("applicationId")),
  });
  const path = admissionPath(formData);
  if (error) back(path, errorMessage(error), "error");
  revalidatePath(path);
  back(path, "The offer is sent.");
}

export async function recordPayment(formData: FormData) {
  const { client } = await context();
  const amount = String(formData.get("amount") ?? "").trim();
  const { error } = await client
    .schema("admissions")
    .rpc("record_installment_paid", {
      p_application: String(formData.get("applicationId")),
      p_level: String(formData.get("level")),
      p_reference: String(formData.get("reference")),
      p_amount: amount === "" ? null : Number(amount),
    });
  const path = admissionPath(formData);
  if (error) back(path, errorMessage(error), "error");
  revalidatePath(path);
  back(path, "The payment is recorded.");
}

export async function finaliseAdmission(formData: FormData) {
  const { client } = await context();
  const { error } = await client
    .schema("admissions")
    .rpc("finalise_admission", {
      p_application: String(formData.get("applicationId")),
    });
  const path = admissionPath(formData);
  if (error) back(path, errorMessage(error), "error");
  revalidatePath(path);
  revalidatePath("/admissions");
  back(path, "The admission number is issued and the seat is held.");
}

export async function promoteWaitlist(formData: FormData) {
  const { client } = await context();
  const { data, error } = await client
    .schema("admissions")
    .rpc("promote_waitlist", {
      p_run: String(formData.get("runId")),
    });
  if (error) back("/admissions", errorMessage(error), "error");
  revalidatePath("/admissions");
  back(
    "/admissions",
    data
      ? "The first applicant on the waitlist is admitted and can be offered a place."
      : "Nobody is waiting for that run.",
  );
}

// Group D: course authoring, build commissions, the pool, staffing and delivery ------------------

/** Calls one learning function and returns to its page with the database's own message. */
async function learningAction(
  path: string,
  fn: string,
  args: Record<string, unknown>,
  success: string,
) {
  const { client } = await context();
  const { error } = await client.schema("learning").rpc(fn, args);
  if (error) back(path, errorMessage(error), "error");
  revalidatePath(path);
  back(path, success);
}

const text = (formData: FormData, key: string) =>
  String(formData.get(key) ?? "").trim();
const maybe = (formData: FormData, key: string) => {
  const value = text(formData, key);
  return value === "" ? null : value;
};

export async function createCourseVersion(formData: FormData) {
  await learningAction(
    "/courses",
    "create_version",
    {
      p_course: text(formData, "courseId"),
      p_hours: Number(formData.get("hours")),
    },
    "A new draft version is open.",
  );
}

export async function setCourseGuide(formData: FormData) {
  await learningAction(
    "/courses",
    "set_guide",
    {
      p_version: text(formData, "versionId"),
      p_software_env: text(formData, "softwareEnv"),
      p_hosted_alternative: text(formData, "hostedAlternative"),
      p_hardware_profile: { cores: 4, memory_gb: 8, disk_gb: 30 },
      p_compute_pack_ref: maybe(formData, "computePackRef"),
      p_family_specific: formData.get("familySpecific") === "on",
    },
    "The guide records the software environment and the free hosted alternative.",
  );
}

export async function addCourseModule(formData: FormData) {
  await learningAction(
    "/courses",
    "add_module",
    {
      p_version: text(formData, "versionId"),
      p_ordinal: Number(formData.get("ordinal")),
      p_title: text(formData, "title"),
    },
    "Module added.",
  );
}

export async function addCourseLesson(formData: FormData) {
  await learningAction(
    "/courses",
    "add_lesson",
    {
      p_module: text(formData, "moduleId"),
      p_ordinal: Number(formData.get("ordinal")),
      p_title: text(formData, "title"),
      p_kind: text(formData, "kind"),
      p_hours: Number(formData.get("hours")),
      p_stream: maybe(formData, "stream"),
    },
    "Lesson added.",
  );
}

export async function addLessonMedia(formData: FormData) {
  await learningAction(
    "/courses",
    "add_lesson_media",
    {
      p_lesson: text(formData, "lessonId"),
      p_stream: maybe(formData, "stream"),
      p_captions_ref: text(formData, "captionsRef"),
      p_transcript_ref: text(formData, "transcriptRef"),
    },
    "Captions and transcript recorded against the lesson.",
  );
}

export async function addCourseLicence(formData: FormData) {
  await learningAction(
    "/courses",
    "add_licence",
    {
      p_version: text(formData, "versionId"),
      p_item_type: text(formData, "itemType"),
      p_item_ref: text(formData, "itemRef"),
      p_licence: text(formData, "licence"),
      p_open_access: formData.get("openAccess") === "on",
    },
    "Licence recorded.",
  );
}

export async function recordWeakComputerTest(formData: FormData) {
  await learningAction(
    "/courses",
    "record_weak_computer_test",
    {
      p_version: text(formData, "versionId"),
      p_result: text(formData, "result"),
      p_notes: maybe(formData, "notes"),
    },
    "The weak-computer test is recorded.",
  );
}

export async function submitCourseVersion(formData: FormData) {
  await learningAction(
    "/courses",
    "submit_version",
    { p_version: text(formData, "versionId") },
    "The course is submitted for quality review.",
  );
}

export async function reviewCourseVersion(formData: FormData) {
  await learningAction(
    "/courses",
    "record_quality_review",
    {
      p_version: text(formData, "versionId"),
      p_checklist: {
        structure: true,
        hours: true,
        guide: true,
        licences: true,
      },
      p_outcome: text(formData, "outcome"),
      p_note: maybe(formData, "note"),
    },
    "The quality review is recorded.",
  );
}

export async function approveCourseVersion(formData: FormData) {
  await learningAction(
    "/courses",
    "approve_version",
    { p_version: text(formData, "versionId") },
    "The Programme Lead approves the course.",
  );
}

export async function directorApproveCourseVersion(formData: FormData) {
  await learningAction(
    "/courses",
    "approve_as_director",
    { p_version: text(formData, "versionId") },
    "The Academic Director gives the final approval.",
  );
}

export async function publishCourseVersion(formData: FormData) {
  await learningAction(
    "/courses",
    "publish_version",
    { p_version: text(formData, "versionId") },
    "The course is published.",
  );
}

export async function retireCourseVersion(formData: FormData) {
  await learningAction(
    "/courses",
    "retire_version",
    {
      p_version: text(formData, "versionId"),
      p_reason: text(formData, "reason"),
    },
    "The version is retired and archived.",
  );
}

export async function addCourseErratum(formData: FormData) {
  await learningAction(
    "/courses",
    "add_erratum",
    {
      p_version: text(formData, "versionId"),
      p_description: text(formData, "description"),
      p_assessed_change: formData.get("assessedChange") === "on",
    },
    "The erratum is approved and announced to the class.",
  );
}

export async function recordLinkCheck(formData: FormData) {
  await learningAction(
    "/courses",
    "register_link_check",
    {
      p_version: text(formData, "versionId"),
      p_url: text(formData, "url"),
      p_ok: text(formData, "ok") === "true",
    },
    "The link check is recorded.",
  );
}

export async function openTakedown(formData: FormData) {
  await learningAction(
    "/courses",
    "open_takedown",
    {
      p_complainant: text(formData, "complainant"),
      p_material_ref: text(formData, "materialRef"),
      p_version: maybe(formData, "versionId"),
    },
    "The take-down is logged; acknowledge it within two working days.",
  );
}

export async function acknowledgeTakedown(formData: FormData) {
  await learningAction(
    "/courses",
    "acknowledge_takedown",
    { p_takedown: text(formData, "takedownId") },
    "The take-down is acknowledged and the material removed pending review.",
  );
}

export async function resolveTakedown(formData: FormData) {
  await learningAction(
    "/courses",
    "resolve_takedown",
    {
      p_takedown: text(formData, "takedownId"),
      p_outcome: text(formData, "outcome"),
      p_rejected: formData.get("rejected") === "on",
    },
    "The take-down is resolved and logged.",
  );
}

export async function commissionBuild(formData: FormData) {
  await learningAction(
    "/commissions",
    "commission_build",
    {
      p_course: text(formData, "courseId"),
      p_instructor: text(formData, "instructorId"),
      p_due_publish_by: text(formData, "duePublishBy"),
    },
    "The build is commissioned; the Finance Officer approves the budget next.",
  );
}

export async function approveBuildBudget(formData: FormData) {
  await learningAction(
    "/commissions",
    "approve_build_budget",
    {
      p_commission: text(formData, "commissionId"),
      p_amount: Number(formData.get("amount")),
    },
    "The build budget is approved.",
  );
}

export async function startBuild(formData: FormData) {
  await learningAction(
    "/commissions",
    "start_build",
    {
      p_commission: text(formData, "commissionId"),
      p_contract_ref: text(formData, "contractRef"),
    },
    "The contract is recorded and the build is under way.",
  );
}

export async function markBuildSubmitted(formData: FormData) {
  await learningAction(
    "/commissions",
    "mark_build_submitted",
    { p_commission: text(formData, "commissionId") },
    "The build is submitted.",
  );
}

export async function markBuildApproved(formData: FormData) {
  await learningAction(
    "/commissions",
    "mark_build_approved",
    { p_commission: text(formData, "commissionId") },
    "The build is approved.",
  );
}

export async function requestScarcityPremium(formData: FormData) {
  await learningAction(
    "/commissions",
    "request_scarcity_premium",
    {
      p_course: text(formData, "courseId"),
      p_pct: Number(formData.get("pct")),
    },
    "The scarcity premium is requested; the Finance Officer approves it.",
  );
}

export async function approveScarcityPremium(formData: FormData) {
  await learningAction(
    "/commissions",
    "approve_scarcity_premium",
    { p_course: text(formData, "courseId") },
    "The scarcity premium is approved.",
  );
}

export async function checkPoolIdentity(formData: FormData) {
  await learningAction(
    "/pool",
    "check_pool_identity",
    { p_application: text(formData, "applicationId") },
    "Identity and qualifications checked.",
  );
}

export async function decidePoolApplication(formData: FormData) {
  await learningAction(
    "/pool",
    "decide_pool_application",
    {
      p_application: text(formData, "applicationId"),
      p_outcome: text(formData, "outcome"),
      p_courses: formData.getAll("courseIds").map(String),
      p_note: maybe(formData, "note"),
    },
    "The panel decision is recorded.",
  );
}

export async function onboardPoolMember(formData: FormData) {
  await learningAction(
    "/pool",
    "onboard_pool_member",
    {
      p_pool: text(formData, "poolId"),
      p_contract_ref: text(formData, "contractRef"),
      p_hours: Number(formData.get("hours")),
    },
    "Onboarding and the contract are recorded; the person is on the bench.",
  );
}

export async function removeFromPool(formData: FormData) {
  await learningAction(
    "/pool",
    "remove_from_pool",
    { p_pool: text(formData, "poolId"), p_reason: text(formData, "reason") },
    "The person leaves the bench until cleared.",
  );
}

export async function reapprovePoolMember(formData: FormData) {
  await learningAction(
    "/pool",
    "reapprove_pool",
    { p_pool: text(formData, "poolId") },
    "The person is re-approved for the coming year.",
  );
}

export async function recordPoolProbation(formData: FormData) {
  await learningAction(
    "/pool",
    "record_probation",
    {
      p_pool: text(formData, "poolId"),
      p_eval: Number(formData.get("eval")),
      p_passed: text(formData, "passed") === "true",
    },
    "The probation outcome is recorded.",
  );
}

export async function generateDemandSheet(formData: FormData) {
  await learningAction(
    "/staffing",
    "generate_demand_sheet",
    { p_intake: text(formData, "intakeId") },
    "The demand sheet is calculated from the approved runs.",
  );
}

export async function approveDemandCost(formData: FormData) {
  await learningAction(
    "/staffing",
    "approve_demand_cost",
    {
      p_sheet: text(formData, "sheetId"),
      p_cost: Number(formData.get("cost")),
    },
    "The Finance Officer approves the cost of the sheet.",
  );
}

export async function assignDelivery(formData: FormData) {
  await learningAction(
    "/staffing",
    "assign_delivery",
    {
      p_run: text(formData, "runId"),
      p_course: text(formData, "courseId"),
      p_section: maybe(formData, "sectionId"),
      p_instructor: text(formData, "instructorId"),
      p_backup: text(formData, "backupId"),
      p_exception_note: maybe(formData, "exceptionNote"),
    },
    "The delivery is proposed to the instructor.",
  );
}

export async function confirmDelivery(formData: FormData) {
  await learningAction(
    "/staffing",
    "confirm_delivery",
    { p_delivery: text(formData, "deliveryId") },
    "The delivery is confirmed with its named backup.",
  );
}

export async function assignMentor(formData: FormData) {
  await learningAction(
    "/staffing",
    "assign_mentor",
    {
      p_section: text(formData, "sectionId"),
      p_mentor: text(formData, "mentorId"),
    },
    "The mentor is assigned to the section.",
  );
}

export async function recordDeliveryResponse(formData: FormData) {
  await learningAction(
    "/staffing",
    "respond_delivery",
    {
      p_delivery: text(formData, "deliveryId"),
      p_accept: text(formData, "accept") === "true",
      p_note: maybe(formData, "note"),
    },
    "Your answer is recorded.",
  );
}

export async function markSessionFailed(formData: FormData) {
  await learningAction(
    "/delivery",
    "mark_session_failed",
    {
      p_session: text(formData, "sessionId"),
      p_reason: text(formData, "reason"),
    },
    "The session is recorded as lost; a replacement is due within 7 days.",
  );
}

export async function scheduleSessionReplacement(formData: FormData) {
  await learningAction(
    "/delivery",
    "schedule_replacement",
    {
      p_session: text(formData, "sessionId"),
      p_starts_at: text(formData, "startsAt"),
      p_minutes: Number(formData.get("minutes")),
    },
    "The replacement session is scheduled.",
  );
}

export async function recordSessionConsent(formData: FormData) {
  await learningAction(
    "/delivery",
    "set_session_consent",
    {
      p_session: text(formData, "sessionId"),
      p_voice_video: formData.get("voiceVideo") === "on",
    },
    "Your consent choice is recorded; attending with the camera off carries no penalty.",
  );
}

export async function acknowledgeReport(formData: FormData) {
  await learningAction(
    "/community",
    "acknowledge_report",
    { p_report: text(formData, "reportId") },
    "The report is acknowledged.",
  );
}

export async function assignInvestigator(formData: FormData) {
  await learningAction(
    "/community",
    "assign_investigator",
    {
      p_report: text(formData, "reportId"),
      p_investigator: text(formData, "investigatorId"),
    },
    "The investigator is assigned.",
  );
}

export async function recordInterimMeasure(formData: FormData) {
  await learningAction(
    "/community",
    "record_interim_measure",
    {
      p_report: text(formData, "reportId"),
      p_measure: text(formData, "measure"),
    },
    "The interim measure is recorded.",
  );
}

export async function decideReport(formData: FormData) {
  await learningAction(
    "/community",
    "decide_report",
    {
      p_report: text(formData, "reportId"),
      p_upheld: text(formData, "upheld") === "true",
      p_outcome: text(formData, "outcome"),
    },
    "The panel decision is recorded.",
  );
}

export async function raiseAnnouncement(formData: FormData) {
  await learningAction(
    "/community",
    "raise_announcement",
    {
      p_scope: text(formData, "scope"),
      p_severity: text(formData, "severity"),
      p_body: text(formData, "body"),
      p_run: maybe(formData, "runId"),
    },
    "The announcement is raised.",
  );
}

import { z } from 'zod';

/** The 17 role types (Master Prompt §4, D100). Changed only by migration. */
export const ROLE_TYPES = [
  'AcademicDirector',
  'ProgrammeLead',
  'Instructor',
  'MentorTA',
  'AssociateModerator',
  'AdmissionOfficer',
  'ExaminationOfficer',
  'Registrar',
  'FinanceOfficer',
  'CurriculumQualityLead',
  'CareerServicesOfficer',
  'AlumniCommsOfficer',
  'Support',
  'SuperAdmin',
  'SystemAdmin',
  'DataProtectionOfficer',
  'Invigilator',
] as const;

export type RoleType = (typeof ROLE_TYPES)[number];

export const ORG_UNIT_TYPES = [
  'Academy',
  'Domain',
  'ProgrammeFamily',
  'Programme',
  'Course',
  'Cohort',
  'Section',
] as const;
export type OrgUnitType = (typeof ORG_UNIT_TYPES)[number];

export const ACCOUNT_KINDS = ['staff', 'student', 'sponsor', 'employer'] as const;
export type AccountKind = (typeof ACCOUNT_KINDS)[number];

export const ACCOUNT_STATUSES = [
  'invited',
  'active',
  'suspended',
  'closed',
  'fee_cleared',
  'full',
] as const;
export type AccountStatus = (typeof ACCOUNT_STATUSES)[number];

export const ROLE_STATUSES = ['active', 'acting', 'revoked', 'expired'] as const;
export type RoleStatus = (typeof ROLE_STATUSES)[number];

export const PANEL_TYPES = ['malpractice_conduct', 'appeals', 'scholarship'] as const;
export type PanelType = (typeof PANEL_TYPES)[number];

export const RECUSAL_REASONS = [
  'taught',
  'marked',
  'moderated',
  'investigated',
  'recommended',
  'personal_interest',
  'handled_under_other_role',
] as const;
export type RecusalReason = (typeof RECUSAL_REASONS)[number];

export const FACTOR_TYPES = ['totp', 'passkey', 'email_code'] as const;
export type FactorType = (typeof FACTOR_TYPES)[number];

export const IDENTITY_CHECKS = ['video', 'selfie_vs_passport_photo', 'not_applicable'] as const;
export type IdentityCheck = (typeof IDENTITY_CHECKS)[number];

export const SESSION_CONTEXTS = ['general', 'exam', 'privileged'] as const;
export type SessionContext = (typeof SESSION_CONTEXTS)[number];

/** Roles that need a phishing-resistant factor, or the logged S4 fallback (D18). */
export const PHISHING_RESISTANT_ROLES: readonly RoleType[] = [
  'SuperAdmin',
  'SystemAdmin',
  'FinanceOfficer',
  'Registrar',
];

/** The three roles that can never be held together (D90 control 3, D101). */
export const SEPARATED_ROLES: readonly RoleType[] = [
  'ExaminationOfficer',
  'FinanceOfficer',
  'Registrar',
];

export const roleTypeSchema = z.enum(ROLE_TYPES);
export const orgUnitTypeSchema = z.enum(ORG_UNIT_TYPES);
export const accountKindSchema = z.enum(ACCOUNT_KINDS);
export const accountStatusSchema = z.enum(ACCOUNT_STATUSES);
export const roleStatusSchema = z.enum(ROLE_STATUSES);
export const panelTypeSchema = z.enum(PANEL_TYPES);
export const recusalReasonSchema = z.enum(RECUSAL_REASONS);
export const identityCheckSchema = z.enum(IDENTITY_CHECKS);
export const sessionContextSchema = z.enum(SESSION_CONTEXTS);

export const emailSchema = z.string().trim().toLowerCase().email().max(255);

export const staffInviteSchema = z.object({
  email: emailSchema,
  displayName: z.string().trim().min(2).max(120),
  phone: z.string().trim().max(32).optional().or(z.literal('')),
  timeZone: z.string().trim().min(3).max(64).default('Africa/Lagos'),
  roleType: roleTypeSchema,
  orgUnitType: orgUnitTypeSchema,
  orgUnitId: z.string().uuid(),
  scopeEndDate: z.string().date().optional().or(z.literal('')),
  reason: z.string().trim().max(500).optional().or(z.literal('')),
});
export type StaffInviteInput = z.infer<typeof staffInviteSchema>;

export const roleAssignmentSchema = z.object({
  userId: z.string().uuid(),
  roleType: roleTypeSchema,
  orgUnitType: orgUnitTypeSchema,
  orgUnitId: z.string().uuid(),
  scopeStartDate: z.string().date().optional().or(z.literal('')),
  scopeEndDate: z.string().date().optional().or(z.literal('')),
  reason: z.string().trim().max(500).optional().or(z.literal('')),
});
export type RoleAssignmentInput = z.infer<typeof roleAssignmentSchema>;

/** The time-boxed roles always carry an end date (D25, D100). */
export const TIME_BOXED_ROLES: readonly RoleType[] = [
  'Instructor',
  'MentorTA',
  'AssociateModerator',
  'Invigilator',
];

export const settingUpdateSchema = z.object({
  key: z.string().trim().min(3).max(120),
  value: z.string().trim().min(1).max(2000),
  reason: z.string().trim().max(500).optional().or(z.literal('')),
});
export type SettingUpdateInput = z.infer<typeof settingUpdateSchema>;

export const panelSchema = z.object({
  panelType: panelTypeSchema,
  caseRef: z.string().trim().min(1).max(120),
  chairId: z.string().uuid(),
  memberIds: z.array(z.string().uuid()).length(2),
});
export type PanelInput = z.infer<typeof panelSchema>;

export const delegationSchema = z.object({
  decisionType: z.string().trim().min(3).max(80),
  toUserId: z.string().uuid(),
  startsOn: z.string().date(),
  endsOn: z.string().date(),
  reason: z.string().trim().min(3).max(500),
});
export type DelegationInput = z.infer<typeof delegationSchema>;

export const capacityMeasureSchema = z.object({
  roleType: roleTypeSchema,
  measureKey: z.string().trim().min(3).max(120),
  value: z.coerce.number(),
  intakeRef: z.string().trim().max(80).optional(),
  notes: z.string().trim().max(500).optional(),
});
export type CapacityMeasure = z.infer<typeof capacityMeasureSchema>;

export const factorResetRequestSchema = z.object({
  subjectUserId: z.string().uuid(),
  identityCheck: identityCheckSchema,
  note: z.string().trim().max(500).optional().or(z.literal('')),
});

/** Event payloads (Architecture Pack section 5). */
export interface EventPayloads {
  'setting.changed': { key: string; value: unknown; owner_role: RoleType };
  'role.assigned': {
    user_id: string;
    role_type: RoleType;
    org_unit_type: OrgUnitType;
    org_unit_id: string;
    scope_end_date: string | null;
  };
  'role.revoked': { user_id: string; role_type: RoleType; reason?: string | null };
  'role.acting_started': {
    role_type: RoleType;
    acting_for: string;
    backup_user: string;
    ends_on: string;
  };
  'role.acting_ended': { role_type: RoleType; user_id: string; reason?: string | null };
  'student.factor_enrolled': { factor_type: FactorType };
  'factor_reset.approved': { subject_user: string; subject_kind: AccountKind };
  'capacity.trigger_met': {
    role_type: RoleType;
    measure_key: string;
    value: number;
    trigger_value: number;
  };
  'panel.created': { panel_type: PanelType; case_ref: string; chair: string };
  'panel.decided': { panel_type: PanelType; case_ref: string; outcome: string };
  'delegation.started': {
    decision_type: string;
    to_user: string;
    starts_on: string;
    ends_on: string;
  };
  'delegation.ended': { decision_type: string; reason?: string | null };
  'task.created': { title: string; owner_role: RoleType; source?: string | null };
}

export interface OutboxEvent<K extends keyof EventPayloads = keyof EventPayloads> {
  id: string;
  event_name: K;
  version: number;
  aggregate_type: string;
  aggregate_id: string | null;
  payload: EventPayloads[K];
  created_at: string;
  published_at: string | null;
}

/** The rows the staff app reads. Generated types replace this once the schema is frozen. */
export interface Profile {
  user_id: string;
  account_kind: AccountKind;
  student_id: string | null;
  display_name: string;
  email: string;
  phone: string | null;
  time_zone: string;
  locale: string;
  status: AccountStatus;
  created_at: string;
  updated_at: string;
}

export interface RoleAssignment {
  id: string;
  user_id: string;
  role_type: RoleType;
  org_unit_type: OrgUnitType;
  org_unit_id: string;
  scope_start_date: string;
  scope_end_date: string | null;
  assigned_by: string | null;
  status: RoleStatus;
  acting_for: string | null;
  reason: string | null;
  created_at: string;
  updated_at: string;
}

export interface ActiveAssignmentView extends RoleAssignment {
  display_name: string;
  account_kind: AccountKind;
  role_label: string;
  pay_tier: string;
  org_unit_name: string;
  org_unit_code: string;
}

export interface SettingRow {
  key: string;
  value: unknown;
  value_type: string;
  owner_role: RoleType;
  default_value: unknown;
  validation: Record<string, unknown> | null;
  description: string;
  changed_by: string | null;
  changed_at: string;
  changed_from_default: boolean;
}

export interface OrgUnit {
  id: string;
  unit_type: OrgUnitType;
  parent_id: string | null;
  code: string;
  name: string;
  status: string;
}

export interface CapacityStatusRow {
  role_type: RoleType;
  measure_key: string;
  trigger_value: number;
  comparison: string;
  action: string;
  latest_value: number | null;
  latest_trigger_met: boolean | null;
  latest_taken_at: string | null;
}

export interface AuditRow {
  id: string;
  at: string;
  actor_user_id: string | null;
  acting_role: RoleType | null;
  acting_scope: Record<string, unknown> | null;
  action: string;
  entity_type: string;
  entity_id: string | null;
  before: unknown;
  after: unknown;
  ip: string | null;
  request_id: string | null;
}

export interface PanelRow {
  id: string;
  panel_type: PanelType;
  case_ref: string;
  status: string;
  outcome: string | null;
  created_at: string;
  decided_at: string | null;
  chair_name: string;
  member_count: number;
}

-- D1: course records, versions, modules, lessons, guides and licences (§3 data model, §9).
-- A course is one row in B's catalogue (D80); its content lives here, in versions.

create table if not exists learning.course_versions (
  id uuid primary key default gen_random_uuid(),
  course_id uuid not null references catalogue.courses(id) on delete cascade,
  version_no integer not null check (version_no >= 1),
  state learning.version_state not null default 'draft',
  course_hours numeric(5, 2) not null check (course_hours > 0),
  guide jsonb not null default '{}'::jsonb,
  authored_by uuid references core.profiles(user_id),
  submitted_at timestamptz,
  published_at timestamptz,
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (course_id, version_no)
);

comment on table learning.course_versions is
  'Draft, submitted, in review, approved, published, retired (§9, CF13). A published version is archived when a later one is published, never deleted.';

create index if not exists course_versions_course_idx on learning.course_versions (course_id);

-- Only one version of a course is published at a time.
create unique index if not exists course_versions_one_published
  on learning.course_versions (course_id) where state = 'published';

create table if not exists learning.modules (
  id uuid primary key default gen_random_uuid(),
  course_version_id uuid not null references learning.course_versions(id) on delete cascade,
  ordinal integer not null check (ordinal >= 1),
  title text not null,
  created_at timestamptz not null default now(),
  unique (course_version_id, ordinal)
);

create table if not exists learning.lessons (
  id uuid primary key default gen_random_uuid(),
  module_id uuid not null references learning.modules(id) on delete cascade,
  ordinal integer not null check (ordinal >= 1),
  title text not null,
  kind learning.lesson_kind not null,
  hours numeric(4, 2) not null check (hours > 0),
  stream_id text,
  created_at timestamptz not null default now(),
  unique (module_id, ordinal)
);

comment on table learning.lessons is
  'A lesson is a video, a reading, guided practice, a demonstration, a live slot or a project brief. There is no quiz kind (§9).';

-- A recorded lesson carries captions and a transcript reviewed by its instructor (CF13).
create table if not exists learning.lesson_media (
  lesson_id uuid primary key references learning.lessons(id) on delete cascade,
  stream_id text,
  captions_ref text,
  transcript_ref text,
  reviewed_by uuid references core.profiles(user_id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists learning.course_guides (
  version_id uuid primary key references learning.course_versions(id) on delete cascade,
  software_env text not null,
  hosted_alternative text not null,
  hardware_profile jsonb not null default '{}'::jsonb,
  compute_pack_ref text,
  weak_computer_test learning.test_result not null default 'pending',
  test_notes text,
  family_specific boolean not null default false,
  updated_at timestamptz not null default now()
);

comment on table learning.course_guides is
  'D14, D107: the software environment, the free hosted alternative and the compute-and-data pack. A cross-listed guide may not depend on one family.';

create table if not exists learning.licences (
  id uuid primary key default gen_random_uuid(),
  version_id uuid not null references learning.course_versions(id) on delete cascade,
  item_type learning.licence_item not null,
  item_ref text not null,
  licence text not null,
  open_access boolean not null default false,
  created_at timestamptz not null default now()
);

comment on table learning.licences is
  'CF13, D107: the licence of every dataset, image, video and reading. A required reading is open access; paywalled material is never required.';

create table if not exists learning.quality_reviews (
  id uuid primary key default gen_random_uuid(),
  version_id uuid not null references learning.course_versions(id) on delete cascade,
  checklist jsonb not null default '{}'::jsonb,
  validator_result jsonb not null default '{}'::jsonb,
  reviewer uuid references core.profiles(user_id),
  outcome learning.review_outcome not null,
  note text,
  at timestamptz not null default now()
);

create table if not exists learning.approvals (
  version_id uuid primary key references learning.course_versions(id) on delete cascade,
  programme_lead_at timestamptz,
  programme_lead_by uuid references core.profiles(user_id),
  quality_lead_at timestamptz,
  quality_lead_by uuid references core.profiles(user_id),
  academic_director_at timestamptz,
  academic_director_by uuid references core.profiles(user_id),
  updated_at timestamptz not null default now()
);

comment on table learning.approvals is
  'D88: the Programme Lead, the Curriculum and Quality Lead and the Academic Director each approve before a course is published. No one approves alone.';

create table if not exists learning.errata (
  id uuid primary key default gen_random_uuid(),
  version_id uuid not null references learning.course_versions(id) on delete cascade,
  description text not null,
  assessed_change boolean not null default false,
  approved_by uuid references core.profiles(user_id),
  announced_at timestamptz,
  created_at timestamptz not null default now()
);

comment on table learning.errata is
  'CF13: during a run only an erratum that does not alter assessed content is allowed, approved by the Curriculum and Quality Lead and announced to the class.';

create table if not exists learning.link_checks (
  id uuid primary key default gen_random_uuid(),
  version_id uuid not null references learning.course_versions(id) on delete cascade,
  url text not null,
  status learning.link_status not null default 'unchecked',
  checked_at timestamptz,
  fixed_at timestamptz,
  unique (version_id, url)
);

create table if not exists learning.takedowns (
  id uuid primary key default gen_random_uuid(),
  complainant text not null,
  material_ref text not null,
  version_id uuid references learning.course_versions(id) on delete set null,
  received_at timestamptz not null default now(),
  acked_at timestamptz,
  removed_at timestamptz,
  status learning.takedown_status not null default 'received',
  outcome text
);

comment on table learning.takedowns is
  'CF13: a rights-holder complaint is acknowledged within 2 working days and the material removed pending review, with the outcome logged.';

create table if not exists learning.offline_packages (
  id uuid primary key default gen_random_uuid(),
  version_id uuid not null references learning.course_versions(id) on delete cascade,
  ref text not null,
  size_mb numeric(8, 2),
  licence text,
  created_at timestamptz not null default now()
);

comment on table learning.offline_packages is
  'CF9: downloadable, versioned packages usable offline, so a weak connection never blocks study.';

create table if not exists learning.viewer_preferences (
  student_id uuid primary key references core.profiles(user_id) on delete cascade,
  data_saver boolean not null default false,
  audio_only boolean not null default false,
  updated_at timestamptz not null default now()
);

comment on table learning.viewer_preferences is
  'CF9: the data-saver switch and the audio-only option. The player is J''s; the preference is D''s.';

create table if not exists learning.watch_progress (
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  lesson_id uuid not null references learning.lessons(id) on delete cascade,
  pct numeric(5, 2) not null default 0 check (pct between 0 and 100),
  updated_at timestamptz not null default now(),
  primary key (student_id, lesson_id)
);

create table if not exists learning.orientation_completions (
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  completed_at timestamptz not null default now(),
  primary key (student_id, level_run_id)
);

comment on table learning.orientation_completions is
  'The Pack gives orientation content and completion to D; B stores the access change that follows (full access, D28).';

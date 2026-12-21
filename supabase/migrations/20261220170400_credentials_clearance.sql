-- G7: certificate clearance, the five checks and the batch release (CF17).

create table if not exists credentials.clearances (
  id uuid primary key default gen_random_uuid(),
  student uuid not null references core.profiles (user_id) on delete cascade,
  programme_id uuid not null references catalogue.programmes (id) on delete cascade,
  status credentials.clearance_status not null default 'pending',
  checks jsonb not null default '{}'::jsonb,
  blocked_reason text,
  first_blocked_at timestamptz,
  run_at timestamptz not null default now(),
  cleared_by uuid references core.profiles (user_id),
  cleared_at timestamptz,
  escalated_at timestamptz,
  unique (student, programme_id)
);

comment on table credentials.clearances is
  'CF17: one clearance record per student and programme, listing each check, its result, who cleared it and when.';

create table if not exists credentials.release_batches (
  id uuid primary key default gen_random_uuid(),
  released_by uuid not null references core.profiles (user_id),
  released_at timestamptz not null default now(),
  document_count integer not null default 0,
  note text
);

comment on table credentials.release_batches is
  'CF17: cleared certificates are released in a batch signed by the Registrar and countersigned by the Academic Director.';

create or replace function credentials.levels_taken(p_student uuid, p_programme uuid)
returns table (level catalogue.level_code, result catalogue.progress_result, level_run_id uuid)
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select p.level, p.result, p.level_run_id
    from catalogue.student_level_progress p
   where p.student_id = p_student and p.programme_id = p_programme
   order by catalogue.level_ordinal(p.level);
$$;

comment on function credentials.levels_taken is
  'D46: the levels a student took; an exempt level is a level taken for the transcript, not a fee line.';

create or replace function credentials.programme_result(p_student uuid, p_programme uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = core, catalogue, assessment, credentials, pg_temp
as $$
declare
  v_levels jsonb;
  v_average numeric(5,2);
  v_band assessment.grade_band;
  v_passed boolean;
  v_final boolean;
  v_advanced_standing boolean;
begin
  select coalesce(jsonb_agg(jsonb_build_object(
           'level', r.level,
           'total', r.total,
           'band', r.band,
           'status', r.status,
           'exempt', p.result = 'exempt') order by catalogue.level_ordinal(r.level)), '[]'::jsonb),
         round(avg(r.total) filter (where p.result <> 'exempt'), 2),
         bool_and(r.status = 'final'),
         bool_and(p.result in ('passed', 'exempt'))
    into v_levels, v_average, v_final, v_passed
    from credentials.levels_taken(p_student, p_programme) p
    left join assessment.results r
      on r.student_id = p_student and r.level_run_id = p.level_run_id
     and r.level = p.level;

  v_band := assessment.band_for(coalesce(v_average, 0));
  select exists (select 1 from credentials.levels_taken(p_student, p_programme) where result = 'exempt')
    into v_advanced_standing;

  return jsonb_build_object(
    'levels', v_levels,
    'average', v_average,
    'band', v_band,
    'final', coalesce(v_final, false),
    'passed', coalesce(v_passed, false),
    'advanced_standing', v_advanced_standing);
end;
$$;

comment on function credentials.programme_result is
  'D43, D46: the equal-weight average of the levels taken; a skipped level is exempt and never averaged.';

create or replace function credentials.unpaid_invoices(p_student uuid, p_programme uuid default null)
returns table (invoice_id uuid, number text, level catalogue.level_code, total numeric, status finance.invoice_status)
language sql
stable
security definer
set search_path = finance, catalogue, pg_temp
as $$
  select i.id, i.number, i.level, i.total, i.status
    from finance.invoices i
   where i.status = 'open'
     and (i.student_id = p_student
          or (i.sponsor_id is not null
              and i.level_run_id in (select p.level_run_id
                                       from catalogue.student_level_progress p
                                      where p.student_id = p_student)))
     and (p_programme is null or i.programme_id = p_programme);
$$;

comment on function credentials.unpaid_invoices is
  'F data read by G: an unpaid invoice blocks a certificate and an official transcript, and a sponsored student follows the sponsor invoice (CF17).';

create or replace function credentials.identity_complete(p_student uuid)
returns boolean
language sql
stable
security definer
set search_path = core, admissions, pg_temp
as $$
  select exists (
    select 1 from admissions.persons p
     where p.user_id = p_student
       and nullif(trim(p.full_name), '') is not null
       and p.date_of_birth is not null
       and p.country_code is not null);
$$;

comment on function credentials.identity_complete is
  'CF17: the identity record holds a name, a date of birth and a country before a certificate is cleared.';

create or replace function credentials.open_blockers(p_student uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = assessment, admissions, pg_temp
as $$
declare
  v_cases integer;
  v_appeals integer;
  v_remarks integer;
begin
  select count(*) into v_cases
    from assessment.cases c
   where c.student_id = p_student and c.status in ('open', 'evidence', 'opinion');
  select count(*) into v_appeals
    from admissions.appeals a
    join admissions.applications ap on ap.id = a.application_id
    join admissions.persons pe on pe.student_id = ap.person_id
   where pe.user_id = p_student and a.status = 'open';
  select count(*) into v_remarks
    from assessment.remarks r
   where r.student_id = p_student and r.status in ('requested', 'assigned');
  return jsonb_build_object('cases', v_cases, 'appeals', v_appeals,
                            'remarks', v_remarks,
                            'total', v_cases + v_appeals + v_remarks);
end;
$$;

comment on function credentials.open_blockers is
  'CF17: an open conduct case, appeal or remarking blocks a certificate.';

create or replace function credentials.clearance_checks(p_student uuid, p_programme uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = core, catalogue, assessment, credentials, pg_temp
as $$
declare
  v_result jsonb := credentials.programme_result(p_student, p_programme);
  v_unpaid integer;
  v_blockers jsonb := credentials.open_blockers(p_student);
  v_account core.account_status;
begin
  select status into v_account from core.profiles where user_id = p_student;
  select count(*) into v_unpaid from credentials.unpaid_invoices(p_student, p_programme);

  return jsonb_build_array(
    jsonb_build_object(
      'check', 'result_final',
      'pass', (v_result ->> 'final')::boolean and (v_result ->> 'passed')::boolean,
      'detail', case when (v_result ->> 'final')::boolean and (v_result ->> 'passed')::boolean
                     then 'The programme result is final'
                     else 'The programme result is not final or not passed yet (D73)' end),
    jsonb_build_object(
      'check', 'fees_paid',
      'pass', v_unpaid = 0,
      'detail', case when v_unpaid = 0 then 'Every instalment is paid or covered'
                     else v_unpaid || ' invoice(s) remain open (D12)' end),
    jsonb_build_object(
      'check', 'no_open_case',
      'pass', (v_blockers ->> 'total')::int = 0,
      'detail', case when (v_blockers ->> 'total')::int = 0 then 'No case, appeal or remarking is open'
                     else 'An open case, appeal or remarking blocks the certificate (CF17)' end),
    jsonb_build_object(
      'check', 'identity_complete',
      'pass', credentials.identity_complete(p_student),
      'detail', case when credentials.identity_complete(p_student) then 'The identity record is complete'
                     else 'The identity record is incomplete (C)' end),
    jsonb_build_object(
      'check', 'good_standing',
      'pass', coalesce(v_account = 'active', false),
      'detail', case when v_account = 'active' then 'The account is in good standing'
                     else 'The account is not active' end));

end;
$$;

comment on function credentials.clearance_checks is
  'CF17: the five checks, each with its result and the reason a student sees when it fails.';

create or replace function credentials.run_clearance(p_student uuid, p_programme uuid)
returns uuid
language plpgsql
security definer
set search_path = core, credentials, audit, pg_temp
as $$
declare
  v_checks jsonb := credentials.clearance_checks(p_student, p_programme);
  v_failed jsonb;
  v_status credentials.clearance_status;
  v_id uuid;
  v_existing credentials.clearances;
begin
  if not core.has_any_role(array['Registrar', 'SuperAdmin']::core.role_type[])
     and core.current_actor() is distinct from p_student
     and not core.is_privileged_context() then
    raise exception 'Clearance is run by the Registrar or read by the student (CF17)' using errcode = '42501';
  end if;

  select jsonb_agg(c) into v_failed from jsonb_array_elements(v_checks) c
   where not (c ->> 'pass')::boolean;

  v_status := case when v_failed is null then 'cleared' else 'blocked' end;

  select * into v_existing from credentials.clearances
   where student = p_student and programme_id = p_programme;

  insert into credentials.clearances (student, programme_id, status, checks, blocked_reason,
                                      first_blocked_at, run_at, cleared_by, cleared_at)
  values (p_student, p_programme, v_status, v_checks,
          case when v_failed is null then null else (v_failed -> 0 ->> 'detail') end,
          case when v_status = 'blocked' then now() end,
          now(),
          case when v_status = 'cleared' then core.current_actor() end,
          case when v_status = 'cleared' then now() end)
  on conflict (student, programme_id) do update
    set status = excluded.status,
        checks = excluded.checks,
        blocked_reason = excluded.blocked_reason,
        first_blocked_at = case when excluded.status = 'blocked'
                                then coalesce(credentials.clearances.first_blocked_at, now())
                                else null end,
        run_at = now(),
        cleared_by = case when excluded.status = 'cleared' then core.current_actor() else null end,
        cleared_at = case when excluded.status = 'cleared' then now() else null end
  returning id into v_id;

  perform audit.log('credentials.clearance_run', 'clearance', v_id::text, null,
                    jsonb_build_object('student', p_student, 'programme', p_programme,
                                       'status', v_status));
  return v_id;
end;
$$;

comment on function credentials.run_clearance is
  'CF17: the five checks run automatically on the final result date and daily after that.';

create or replace function credentials.clearance_for(p_student uuid, p_programme uuid)
returns credentials.clearances
language sql
stable
security definer
set search_path = credentials, pg_temp
as $$
  select c.* from credentials.clearances c
   where c.student = p_student and c.programme_id = p_programme;
$$;

create or replace function credentials.is_cleared(p_student uuid, p_programme uuid)
returns boolean
language sql
stable
security definer
set search_path = credentials, pg_temp
as $$
  select exists (select 1 from credentials.clearances c
                  where c.student = p_student and c.programme_id = p_programme
                    and c.status = 'cleared');
$$;

-- CF17: the Registrar releases cleared certificates in a batch.
create or replace function credentials.release_batch(p_documents uuid[], p_note text default null)
returns uuid
language plpgsql
security definer
set search_path = core, credentials, audit, pg_temp
as $$
declare
  v_batch uuid;
  v_doc credentials.documents;
  v_clearance credentials.clearances;
begin
  if not core.has_role('Registrar') then
    raise exception 'Only the Registrar releases a certificate batch (CF17)' using errcode = '42501';
  end if;
  if p_documents is null or array_length(p_documents, 1) is null then
    raise exception 'A release batch holds at least one document (CF17)' using errcode = '23514';
  end if;

  insert into credentials.release_batches (released_by, document_count, note)
  values (core.current_actor(), cardinality(p_documents), p_note)
  returning id into v_batch;

  for v_doc in select * from credentials.documents where id = any (p_documents) loop
    if v_doc.document_type <> 'certificate' then
      raise exception '% is not a certificate; only certificates are released in a batch (CF17)',
        v_doc.reference using errcode = '23514';
    end if;
    if v_doc.status <> 'issued' then
      raise exception '% is not issued (CF17)', v_doc.reference using errcode = '23514';
    end if;

    select * into v_clearance from credentials.clearances
     where student = v_doc.person_id and programme_id = v_doc.programme_id;
    if v_clearance.id is null or v_clearance.status <> 'cleared' then
      raise exception 'A certificate is not issued while any clearance check fails (CF17)'
        using errcode = '23514';
    end if;

    perform credentials.assert_signed(v_doc.id);

    update credentials.documents set batch_id = v_batch where id = v_doc.id;
  end loop;

  perform audit.log('credentials.batch_released', 'release_batch', v_batch::text, null,
                    jsonb_build_object('count', cardinality(p_documents)));
  perform core.emit_event('certificate.released', 1, 'release_batch', v_batch,
    jsonb_build_object('count', cardinality(p_documents)));
  return v_batch;
end;
$$;

comment on function credentials.release_batch is
  'CF17: a batch needs a cleared record and both signatures; issuing a certificate makes the graduate an alumnus (H).';

create or replace function credentials.clearance_due(p_days integer default null)
returns table (student uuid, programme_id uuid, blocked_since timestamptz, reason text)
language sql
stable
security definer
set search_path = core, credentials, pg_temp
as $$
  select c.student, c.programme_id, c.first_blocked_at, c.blocked_reason
    from credentials.clearances c
   where c.status = 'blocked'
     and c.escalated_at is null
     and c.first_blocked_at <= now() - make_interval(days =>
           coalesce(p_days, coalesce(core.get_setting_int('credentials.clearance_escalate_days'), 30)))
   order by c.first_blocked_at;
$$;

comment on function credentials.clearance_due is
  'CF17: a block unresolved after 30 days (data) is escalated to the Registrar.';

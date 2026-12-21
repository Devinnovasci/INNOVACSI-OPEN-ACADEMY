-- G: the scheduled jobs of the group, each idempotent and logged (Pack S7).

-- CF17: clearance runs automatically on the final result date and daily after that.
create or replace function credentials.job_clearance()
returns integer
language plpgsql
security definer
set search_path = core, catalogue, assessment, credentials, ops, pg_temp
as $$
declare
  v_row record;
  v_due record;
  v_count integer := 0;
begin
  for v_row in
    select p.student_id, p.programme_id
      from catalogue.student_level_progress p
     where p.level = 'advanced'
       and p.result = 'passed'
       and not exists (select 1 from credentials.clearances c
                        where c.student = p.student_id and c.programme_id = p.programme_id
                          and c.status = 'cleared')
     group by p.student_id, p.programme_id
  loop
    perform credentials.run_clearance(v_row.student_id, v_row.programme_id);
    v_count := v_count + 1;
  end loop;

  for v_due in select * from credentials.clearance_due() loop
    perform core.create_task(
      'Certificate clearance blocked for 30 days', 'Registrar',
      'Student ' || v_due.student || ' on programme ' || v_due.programme_id
      || ': ' || coalesce(v_due.reason, 'a check fails') || ' (CF17)',
      now(), 'credentials_clearance');
    update credentials.clearances set escalated_at = now()
     where student = v_due.student and programme_id = v_due.programme_id;
    v_count := v_count + 1;
  end loop;

  return v_count;
end;
$$;

comment on function credentials.job_clearance is
  'CF17: runs the five checks for each finished student and escalates a block older than 30 days.';

-- D99: a renewal alert 60 days before expiry.
create or replace function credentials.job_signing_renewal()
returns integer
language plpgsql
security definer
set search_path = core, credentials, pg_temp
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in select * from credentials.certificates_expiring() loop
    perform core.create_task(
      'Signing certificate expires in ' || v_row.days_left || ' days', 'Registrar',
      'Serial ' || v_row.serial || ' for role ' || v_row.role || ' expires on ' || v_row.valid_to
      || ' (D99)',
      v_row.valid_to::timestamptz, 'credentials_signing_renewal');
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

comment on function credentials.job_signing_renewal is
  'D99: alerts the Registrar 60 days before a signing certificate expires.';

-- D99: a certificate is revoked at once when the holder's role ends.
create or replace function credentials.job_certificate_revocation()
returns integer
language plpgsql
security definer
set search_path = core, credentials, pg_temp
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in
    select c.id, c.serial, c.holder, c.role
      from credentials.signing_certificates c
     where c.status = 'active'
       and not exists (
         select 1 from core.role_assignments ra
          where ra.user_id = c.holder and ra.role_type = c.role and ra.status = 'active')
  loop
    perform credentials.revoke_certificate(v_row.id, 'The holder no longer holds the role (D99)');
    v_count := v_count + 1;
  end loop;

  update credentials.signing_certificates
     set status = 'expired'
   where status = 'active' and valid_to < current_date;

  return v_count;
end;
$$;

comment on function credentials.job_certificate_revocation is
  'D99: revokes a signing certificate when its holder''s role ends and expires the past ones.';

-- CF16: a proof of enrolment is issued within 2 working days.
create or replace function credentials.job_request_sla()
returns integer
language plpgsql
security definer
set search_path = core, credentials, pg_temp
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in select * from credentials.request_sla_overdue() loop
    perform core.create_task(
      'Document request past its date', 'Registrar',
      'Request ' || v_row.request_id || ' for student ' || v_row.student
      || ' was due on ' || v_row.due_on || ' (CF16)',
      v_row.due_on::timestamptz, 'credentials_request_sla');
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

comment on function credentials.job_request_sla is
  'CF16: reports a proof of enrolment still open past its 2-working-day date.';

-- CF6: a withdrawn item leaves public and employer views within 30 days.
create or replace function credentials.job_consent_removal()
returns integer
language plpgsql
security definer
set search_path = core, credentials, pg_temp
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in select * from credentials.consents_to_remove() loop
    update credentials.work_consents set removed_at = now() where id = v_row.consent_id;
    perform core.emit_event('portfolio.consent_removed', 1, 'portfolio_item', v_row.item_id,
      jsonb_build_object('student', v_row.student, 'withdrawn_at', v_row.withdrawn_at));
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

comment on function credentials.job_consent_removal is
  'CF6: removes a withdrawn item from public and employer views within the 30-day window.';

-- C: the funnel (CF10): leads, attribution, reminders and the reportable stages.

create or replace function admissions.job_application_reminders()
returns integer
language plpgsql
security definer
set search_path = admissions, core, pg_temp
as $$
declare
  v_days integer[];
  v_day integer;
  v_app record;
  v_written integer;
  v_total integer := 0;
begin
  select coalesce(array_agg(x::integer), array[3, 10])
    into v_days
  from jsonb_array_elements_text(
    coalesce(core.get_setting('admissions.reminder_days')::jsonb, '[3, 10]'::jsonb)) x;

  foreach v_day in array v_days
  loop
    for v_app in
      select a.id, a.lead_id
      from admissions.applications a
      where a.status = 'draft'
        and a.created_at <= now() - make_interval(days => v_day)
        and a.created_at > now() - make_interval(days => v_day + 1)
    loop
      insert into admissions.reminders (application_id, day)
      values (v_app.id, v_day)
      on conflict (application_id, day) do nothing;

      get diagnostics v_written = row_count;
      continue when v_written = 0;

      if v_app.lead_id is not null then
        perform admissions.record_lead_event(
          v_app.lead_id, 'draft_saved',
          jsonb_build_object('application', v_app.id, 'reminder_day', v_day)
        );
      end if;

      perform core.emit_event('application.reminder', 1, 'application', v_app.id,
                              jsonb_build_object('day', v_day));
      v_total := v_total + 1;
    end loop;
  end loop;

  return v_total;
end;
$$;

comment on function admissions.job_application_reminders() is
  'CF10: a saved draft is reminded at 3 and 10 days (data), once per mark.';

create or replace view admissions.v_funnel as
select
  l.source_campaign,
  l.source_partner,
  count(distinct l.id) filter (where l.stage = 'lead') as leads,
  count(distinct l.id) filter (where l.stage = 'applicant') as applicants,
  count(distinct l.id) filter (where l.stage = 'admitted') as admitted,
  count(distinct l.id) filter (where l.stage = 'enrolled') as enrolled
from admissions.leads l
group by l.source_campaign, l.source_partner;

comment on view admissions.v_funnel is
  'CF10: every stage and source is reportable, so a channel is judged on enrolments, not clicks.';

create or replace view admissions.v_queue as
select
  a.id,
  a.person_id,
  p.full_name,
  p.country_code,
  a.programme_id,
  a.level_run_id,
  a.entry_route,
  a.status,
  a.submitted_at,
  a.decided_at,
  (select count(*) from admissions.application_documents d where d.application_id = a.id) as documents,
  (select count(*) from admissions.application_documents d
    where d.application_id = a.id and d.verification_status = 'pending') as documents_pending,
  (select count(*) from admissions.level_payments lp where lp.application_id = a.id) as payments,
  (select e.admission_number from admissions.enrolments e where e.application_id = a.id) as admission_number
from admissions.applications a
join admissions.persons p on p.student_id = a.person_id;

comment on view admissions.v_queue is
  'The Admission Officer''s queue: documents, payments and the admission number in one row.';

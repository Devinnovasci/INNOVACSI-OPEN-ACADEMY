-- H7: the remaining job of the group (Pack S7). The others live beside their rules.
-- Group K owns the runner and the schedule.

create or replace function engage.job_share_removal()
returns integer
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  -- A revoked share leaves every employer view at once; the view log is then
  -- minimised so the employer keeps no trace of the item (CF11, CF6).
  for v_row in
    select s.id, s.employer, s.student
      from engage.portfolio_shares s
     where s.revoked_at is not null and s.purged_at is null
  loop
    delete from engage.portfolio_views v
     where v.employer = v_row.employer and v.student = v_row.student;
    update engage.portfolio_shares set purged_at = now() where id = v_row.id;
    perform audit.log('engage.share_purged', 'share', v_row.id::text, null,
                      jsonb_build_object('employer', v_row.employer));
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

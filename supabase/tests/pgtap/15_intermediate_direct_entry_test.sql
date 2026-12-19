begin;

select plan(5);

select has_column(
  'academic', 'level_runs', 'enforce_entry_level',
  'level_runs has the opt-in entry-level lock flag'
);

select col_not_null(
  'academic', 'level_runs', 'enforce_entry_level',
  'the lock flag is not null'
);

select col_default_is(
  'academic', 'level_runs', 'enforce_entry_level', 'false',
  'the lock flag defaults to false so existing runs keep their behaviour'
);

select has_trigger(
  'admissions', 'applications', 'trg_entry_level_lock',
  'applications are checked against the run entry level'
);

select has_trigger(
  'admissions', 'decisions', 'trg_entry_level_lock_decision',
  'decisions are checked against the run entry level'
);

select * from finish();

rollback;

begin;

select plan(10);

select has_view('api', 'public_level_runs', 'public level runs are exposed through api');
select has_view('api', 'admission_queue', 'the admissions queue is exposed through api');
select has_view('api', 'finance_fee_lines', 'fee lines are exposed through api');
select has_view('api', 'finance_retainers', 'retainers are exposed through api');
select has_view('api', 'finance_rate_card', 'the rate card is exposed through api');

select has_function('api', 'start_application', 'applicants can start an application');
select has_function('api', 'decide_application', 'admissions can record a decision');
select has_function('api', 'create_fee_line', 'finance can create a fee line');
select has_function('api', 'set_retainer', 'finance can set a retainer');
select has_function('api', 'set_rate_card', 'finance can set a rate card item');

select * from finish();

rollback;

-- H: Row Level Security on every engage table, default deny (Pack S3).
-- A person reads their own record; each office reads what it owns; the public site
-- reads published pages only, and the Asset Vault stays closed (CF20).

alter table engage.message_templates enable row level security;
alter table engage.providers enable row level security;
alter table engage.preferences enable row level security;
alter table engage.subscribers enable row level security;
alter table engage.messages enable row level security;
alter table engage.campaigns enable row level security;
alter table engage.campaign_recipients enable row level security;
alter table engage.employers enable row level security;
alter table engage.opportunities enable row level security;
alter table engage.opportunity_applications enable row level security;
alter table engage.portfolio_shares enable row level security;
alter table engage.portfolio_views enable row level security;
alter table engage.portfolio_reviews enable row level security;
alter table engage.guest_sessions enable row level security;
alter table engage.reference_requests enable row level security;
alter table engage.alumni enable row level security;
alter table engage.consents enable row level security;
alter table engage.chapters enable row level security;
alter table engage.chapter_members enable row level security;
alter table engage.mentor_offers enable row level security;
alter table engage.mentorships enable row level security;
alter table engage.alumni_events enable row level security;
alter table engage.event_rsvps enable row level security;
alter table engage.gifts enable row level security;
alter table engage.referral_codes enable row level security;
alter table engage.referral_events enable row level security;
alter table engage.referral_attributions enable row level security;
alter table engage.referral_reviews enable row level security;
alter table engage.ceremonies enable row level security;
alter table engage.ceremony_attendance enable row level security;
alter table engage.circulars enable row level security;
alter table engage.circular_acknowledgements enable row level security;
alter table engage.banners enable row level security;
alter table engage.news enable row level security;
alter table engage.public_pages enable row level security;
alter table engage.public_people enable row level security;
alter table engage.testimonials enable row level security;
alter table engage.signposting enable row level security;
alter table engage.outcomes_surveys enable row level security;
alter table engage.outcome_responses enable row level security;
alter table engage.programme_reviews enable row level security;
alter table engage.review_actions enable row level security;
alter table engage.risks enable row level security;
alter table engage.management_reviews enable row level security;

drop policy if exists message_templates_staff on engage.message_templates;
create policy message_templates_staff on engage.message_templates
  for select to authenticated using (engage.is_comms_staff() or core.has_role('SuperAdmin'));
drop policy if exists providers_admin on engage.providers;
create policy providers_admin on engage.providers
  for select to authenticated using (core.has_any_role(array['SuperAdmin', 'SystemAdmin']::core.role_type[]));

drop policy if exists preferences_self on engage.preferences;
create policy preferences_self on engage.preferences
  for select to authenticated using (user_id = core.current_actor());
drop policy if exists subscribers_self on engage.subscribers;
create policy subscribers_self on engage.subscribers
  for select to authenticated
  using (engage.is_comms_staff()
         or user_id = core.current_actor()
         or lower(email) = (select lower(p.email) from core.profiles p
                             where p.user_id = core.current_actor()));
drop policy if exists messages_self on engage.messages;
create policy messages_self on engage.messages
  for select to authenticated using (recipient = core.current_actor() or engage.is_comms_staff());

drop policy if exists campaigns_staff on engage.campaigns;
create policy campaigns_staff on engage.campaigns
  for select to authenticated using (engage.is_comms_staff());
drop policy if exists campaign_recipients_staff on engage.campaign_recipients;
create policy campaign_recipients_staff on engage.campaign_recipients
  for select to authenticated using (engage.is_comms_staff());

-- The employer directory is visible to signed-in people once the partner is verified.
drop policy if exists employers_directory on engage.employers;
create policy employers_directory on engage.employers
  for select to authenticated
  using (status = 'verified' or user_id = core.current_actor() or engage.is_career_staff()
         or core.has_role('AcademicDirector'));
drop policy if exists opportunities_read on engage.opportunities;
create policy opportunities_read on engage.opportunities
  for select to authenticated
  using (status = 'approved' or engage.is_career_staff()
         or exists (select 1 from engage.employers e
                     where e.id = opportunities.employer and e.user_id = core.current_actor()));
drop policy if exists opportunity_applications_read on engage.opportunity_applications;
create policy opportunity_applications_read on engage.opportunity_applications
  for select to authenticated
  using (student = core.current_actor() or engage.is_career_staff()
         or exists (select 1 from engage.opportunities o
                      join engage.employers e on e.id = o.employer
                     where o.id = opportunity_applications.opportunity
                       and e.user_id = core.current_actor()));
drop policy if exists portfolio_shares_read on engage.portfolio_shares;
create policy portfolio_shares_read on engage.portfolio_shares
  for select to authenticated
  using (student = core.current_actor() or engage.is_career_staff()
         or exists (select 1 from engage.employers e
                     where e.id = portfolio_shares.employer and e.user_id = core.current_actor()));
-- Every employer view is visible to the student (CF11).
drop policy if exists portfolio_views_read on engage.portfolio_views;
create policy portfolio_views_read on engage.portfolio_views
  for select to authenticated
  using (student = core.current_actor() or engage.is_career_staff()
         or exists (select 1 from engage.employers e
                     where e.id = portfolio_views.employer and e.user_id = core.current_actor()));
drop policy if exists portfolio_reviews_read on engage.portfolio_reviews;
create policy portfolio_reviews_read on engage.portfolio_reviews
  for select to authenticated
  using (student = core.current_actor() or engage.is_career_staff()
         or core.has_role('AcademicDirector') or core.has_role('ProgrammeLead'));
drop policy if exists guest_sessions_read on engage.guest_sessions;
create policy guest_sessions_read on engage.guest_sessions
  for select to authenticated using (true);
drop policy if exists reference_requests_read on engage.reference_requests;
create policy reference_requests_read on engage.reference_requests
  for select to authenticated
  using (student = core.current_actor() or assigned_to = core.current_actor()
         or engage.is_career_staff() or core.has_role('AcademicDirector'));

drop policy if exists alumni_self on engage.alumni;
create policy alumni_self on engage.alumni
  for select to authenticated
  using (student = core.current_actor() or engage.is_comms_staff()
         or core.has_role('AcademicDirector') or engage.is_career_staff());
drop policy if exists consents_self on engage.consents;
create policy consents_self on engage.consents
  for select to authenticated
  using (person = core.current_actor() or engage.is_comms_staff()
         or core.has_role('DataProtectionOfficer'));
drop policy if exists chapters_read on engage.chapters;
create policy chapters_read on engage.chapters
  for select to authenticated using (status = 'approved' or engage.is_comms_staff());
drop policy if exists chapter_members_read on engage.chapter_members;
create policy chapter_members_read on engage.chapter_members
  for select to authenticated using (alumnus = core.current_actor() or engage.is_comms_staff());
drop policy if exists mentor_offers_read on engage.mentor_offers;
create policy mentor_offers_read on engage.mentor_offers
  for select to authenticated using (active or alumnus = core.current_actor() or engage.is_career_staff());
drop policy if exists mentorships_read on engage.mentorships;
create policy mentorships_read on engage.mentorships
  for select to authenticated
  using (mentor = core.current_actor() or student = core.current_actor() or engage.is_career_staff());
drop policy if exists alumni_events_read on engage.alumni_events;
create policy alumni_events_read on engage.alumni_events
  for select to authenticated using (true);
drop policy if exists event_rsvps_read on engage.event_rsvps;
create policy event_rsvps_read on engage.event_rsvps
  for select to authenticated using (person = core.current_actor() or engage.is_comms_staff());
drop policy if exists gifts_read on engage.gifts;
create policy gifts_read on engage.gifts
  for select to authenticated
  using (donor = core.current_actor() or engage.is_comms_staff() or finance.is_money_reader());

drop policy if exists referral_codes_self on engage.referral_codes;
create policy referral_codes_self on engage.referral_codes
  for select to authenticated using (owner = core.current_actor() or engage.is_comms_staff());
drop policy if exists referral_events_read on engage.referral_events;
create policy referral_events_read on engage.referral_events
  for select to authenticated
  using (engage.is_comms_staff()
         or exists (select 1 from engage.referral_codes c
                     where c.code = referral_events.code and c.owner = core.current_actor()));
drop policy if exists referral_attributions_read on engage.referral_attributions;
create policy referral_attributions_read on engage.referral_attributions
  for select to authenticated
  using (referrer = core.current_actor() or referred = core.current_actor()
         or engage.is_comms_staff() or finance.is_money_reader());
drop policy if exists referral_reviews_read on engage.referral_reviews;
create policy referral_reviews_read on engage.referral_reviews
  for select to authenticated using (engage.is_comms_staff() or finance.is_money_reader());

drop policy if exists ceremonies_read on engage.ceremonies;
create policy ceremonies_read on engage.ceremonies
  for select to authenticated using (true);
drop policy if exists ceremony_attendance_read on engage.ceremony_attendance;
create policy ceremony_attendance_read on engage.ceremony_attendance
  for select to authenticated
  using (person = core.current_actor()
         or core.has_any_role(array['Registrar', 'AcademicDirector', 'SuperAdmin']::core.role_type[]));

drop policy if exists circulars_read on engage.circulars;
create policy circulars_read on engage.circulars
  for select to authenticated
  using (core.has_any_role(array['Registrar', 'AcademicDirector', 'SuperAdmin']::core.role_type[])
         or audience = 'all'
         or (audience = 'staff' and core.is_staff())
         or (audience = 'students' and exists (select 1 from core.profiles p
                                                where p.user_id = core.current_actor()
                                                  and p.account_kind = 'student')));
drop policy if exists circular_acks_read on engage.circular_acknowledgements;
create policy circular_acks_read on engage.circular_acknowledgements
  for select to authenticated
  using (person = core.current_actor()
         or core.has_any_role(array['Registrar', 'AcademicDirector', 'SuperAdmin']::core.role_type[]));

drop policy if exists banners_staff on engage.banners;
create policy banners_staff on engage.banners
  for select to authenticated using (engage.is_comms_staff() or active);
drop policy if exists news_read on engage.news;
create policy news_read on engage.news
  for select to authenticated using (status = 'published' or engage.is_comms_staff());
drop policy if exists pages_read on engage.public_pages;
create policy pages_read on engage.public_pages
  for select to authenticated using (status = 'published' or engage.is_comms_staff());
drop policy if exists people_read on engage.public_people;
create policy people_read on engage.public_people
  for select to authenticated using (published or engage.is_comms_staff());
drop policy if exists testimonials_read on engage.testimonials;
create policy testimonials_read on engage.testimonials
  for select to authenticated using (approved or engage.is_comms_staff());
drop policy if exists signposting_read on engage.signposting;
create policy signposting_read on engage.signposting
  for select to authenticated using (true);

drop policy if exists outcomes_surveys_read on engage.outcomes_surveys;
create policy outcomes_surveys_read on engage.outcomes_surveys
  for select to authenticated
  using (graduate = core.current_actor() or engage.is_career_staff()
         or core.has_role('AcademicDirector'));
drop policy if exists outcome_responses_read on engage.outcome_responses;
create policy outcome_responses_read on engage.outcome_responses
  for select to authenticated
  using (exists (select 1 from engage.outcomes_surveys s
                  where s.id = outcome_responses.survey
                    and (s.graduate = core.current_actor() or engage.is_career_staff()
                         or core.has_role('AcademicDirector'))));

drop policy if exists programme_reviews_read on engage.programme_reviews;
create policy programme_reviews_read on engage.programme_reviews
  for select to authenticated
  using (core.has_any_role(array['AcademicDirector', 'SuperAdmin']::core.role_type[])
         or core.has_role('ProgrammeLead'));
drop policy if exists review_actions_read on engage.review_actions;
create policy review_actions_read on engage.review_actions
  for select to authenticated
  using (core.has_any_role(array['AcademicDirector', 'SuperAdmin', 'ProgrammeLead']::core.role_type[]));
drop policy if exists risks_read on engage.risks;
create policy risks_read on engage.risks
  for select to authenticated
  using (core.has_any_role(array['AcademicDirector', 'FinanceOfficer', 'SuperAdmin']::core.role_type[]));
drop policy if exists management_reviews_read on engage.management_reviews;
create policy management_reviews_read on engage.management_reviews
  for select to authenticated
  using (core.has_any_role(array['AcademicDirector', 'SuperAdmin']::core.role_type[]));

-- The public site reads published content with the anon key, and nothing else (CF20).
drop policy if exists news_public on engage.news;
create policy news_public on engage.news
  for select to anon using (status = 'published');
drop policy if exists pages_public on engage.public_pages;
create policy pages_public on engage.public_pages
  for select to anon using (status = 'published');
drop policy if exists people_public on engage.public_people;
create policy people_public on engage.public_people
  for select to anon using (published);
drop policy if exists testimonials_public on engage.testimonials;
create policy testimonials_public on engage.testimonials
  for select to anon using (approved);
drop policy if exists signposting_public on engage.signposting;
create policy signposting_public on engage.signposting
  for select to anon using (true);
drop policy if exists banners_public on engage.banners;
create policy banners_public on engage.banners
  for select to anon using (active and starts_at <= now() and (ends_at is null or ends_at > now()));
drop policy if exists alumni_events_public on engage.alumni_events;
create policy alumni_events_public on engage.alumni_events
  for select to anon using (true);

-- API roles read; every write goes through a scoped function (Pack S3).
grant usage on schema engage to anon, authenticated;
grant select on all tables in schema engage to authenticated;
grant select on engage.public_pages, engage.public_people, engage.news, engage.testimonials,
               engage.signposting, engage.banners, engage.alumni_events to anon;

grant execute on function engage.subscribe(text, text) to anon, authenticated;
grant execute on function engage.unsubscribe(text) to anon, authenticated;
grant execute on function engage.track_referral(text, engage.referral_event, text) to anon, authenticated;
grant execute on function engage.register_employer(text, engage.employer_type, text, text, text, text)
  to anon, authenticated;
grant execute on function engage.brand_kit() to anon, authenticated;
grant execute on function engage.active_banners() to anon, authenticated;
grant execute on function engage.render(text, jsonb) to anon, authenticated;

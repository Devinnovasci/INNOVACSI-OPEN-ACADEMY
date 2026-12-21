-- Group K: one consent screen per optional use, each with its own wording and version (K §12).
insert into ops.consent_wording (purpose, version, text) values
  ('marketing', 1, 'Send me news and offers by email. I can withdraw this at any time.'),
  ('alumni_directory', 1, 'Show my name, programme and graduation year in the alumni directory.'),
  ('voice_or_video', 1, 'Use my voice or video in live sessions. If I decline, my camera stays off and I stay muted with no penalty.'),
  ('face_check', 1, 'Take periodic still-image face checks and record my screen during proctored assessments. If I decline, an alternative sitting is arranged with no penalty.'),
  ('portfolio_sharing', 1, 'Share the portfolio items I choose, item by item, with employers. I can revoke any item.'),
  ('grade_display', 1, 'Show my results to the sponsor who funded my place.'),
  ('sponsor_result_sharing', 1, 'Show my results to the sponsor who nominated me.'),
  ('at_risk_analytics', 1, 'Use my engagement signals so a mentor can offer help early. Watching every recording never flags me.'),
  ('employer_contact', 1, 'Let an employer I applied to contact me directly.'),
  ('outcomes_report', 1, 'Include my anonymised outcome in the Academy outcomes report.')
on conflict (purpose, version) do nothing;

-- G: the document library mapping of Master §13 as data (D99, CF16).
-- Changing a row here changes what every render carries, without a deployment.

insert into credentials.document_marks
  (document_type, label, prefix, mark, watermark, signature_rule, stamps)
values
  ('certificate', 'Certificate', 'CERT', 'seal', 'strong', 'registrar_and_director', array['ISSUED']),
  ('transcript', 'Transcript', 'TRNS', 'seal', 'strong', 'registrar_and_director',
   array['OFFICIAL', 'registrar']),
  ('certified_copy', 'Certified true copy', 'CTC', 'seal', 'strong', 'registrar',
   array['CERTIFIED TRUE COPY', 'registrar']),
  ('level_statement', 'Level completion statement', 'LVL', 'seal', 'light', 'registrar', array['OFFICIAL']),
  ('provisional_statement', 'Provisional statement of results', 'PROV', 'seal', 'light', 'registrar',
   array['PROVISIONAL']),
  ('proof_of_enrolment', 'Proof of enrolment', 'POE', 'seal', 'light', 'registrar',
   array['OFFICIAL', 'registrar']),
  ('enrolment_confirmation', 'Enrolment confirmation', 'ENRC', 'seal', 'light', 'system', array[]::text[]),
  ('exam_slip', 'Exam slip and personalised timetable', 'EXSL', 'seal', 'light', 'system', array[]::text[]),
  ('change_notice', 'Student change notice', 'CHG', 'seal', 'light', 'registrar', array['OFFICIAL']),
  ('student_id_card', 'Digital student ID card', 'IDC', 'seal', 'none', 'system', array[]::text[]),
  ('admission_letter', 'Admission letter', 'ADM', 'seal', 'light', 'registrar', array['admissions_office']),
  ('scholarship_letter', 'Scholarship award letter', 'SCH', 'seal', 'light', 'registrar',
   array['APPROVED', 'academic_director']),
  ('invoice', 'Invoice', 'INV', 'seal', 'light', 'none', array[]::text[]),
  ('receipt', 'Receipt', 'RCP', 'seal', 'light', 'none', array['PAID', 'finance_office']),
  ('credit_note', 'Credit note', 'CRN', 'seal', 'light', 'none', array['finance_office']),
  ('refund_note', 'Refund note', 'RFN', 'seal', 'light', 'none', array['finance_office']),
  ('sponsor_confirmation', 'Sponsor confirmation', 'SPC', 'seal', 'light', 'registrar', array['OFFICIAL']),
  ('sponsor_results_report', 'Sponsor results report', 'SPR', 'seal', 'light', 'registrar', array['OFFICIAL']),
  ('appointment_letter', 'Appointment or engagement letter', 'APPT', 'seal', 'light',
   'director_or_programme_lead', array['OFFICIAL', 'academic_director']),
  ('certificate_of_service', 'Certificate of service', 'COS', 'seal', 'light',
   'director_or_programme_lead', array['OFFICIAL', 'academic_director']),
  ('reference_letter', 'Reference letter', 'REF', 'seal', 'light',
   'director_or_programme_lead', array['OFFICIAL', 'academic_director']),
  ('circular', 'Circular and official letter', 'CIRC', 'seal', 'light', 'registrar_or_director',
   array['OFFICIAL']),
  ('conduct_letter', 'Conduct or appeal outcome letter', 'COND', 'seal', 'none', 'director',
   array['CONFIDENTIAL']),
  ('publication', 'Publication', 'PUB', 'seal', 'none', 'system', array[]::text[])
on conflict (document_type) do nothing;

-- The 29 stamps (D99): 11 officer and office, 3 Programme Lead by Domain, 15 functional.
insert into credentials.stamps (code, kind, label, domain_code)
values
  ('academic_director', 'officer', 'Academic Director', null),
  ('registrar', 'officer', 'Registrar', null),
  ('admissions_office', 'officer', 'Admissions Office', null),
  ('examinations_office', 'officer', 'Examinations Office', null),
  ('finance_office', 'officer', 'Finance Office', null),
  ('student_support', 'officer', 'Student Support', null),
  ('career_services', 'officer', 'Career Services', null),
  ('alumni_comms', 'officer', 'Alumni and Communications', null),
  ('curriculum_quality', 'officer', 'Curriculum and Quality', null),
  ('data_protection', 'officer', 'Data Protection Office', null),
  ('programme_lead', 'officer', 'Programme Lead', null),
  ('programme_lead_cls', 'programme_lead', 'Programme Lead — Computational Life Sciences', 'CLS'),
  ('programme_lead_cms', 'programme_lead', 'Programme Lead — Computational Molecular Sciences', 'CMS'),
  ('programme_lead_das', 'programme_lead', 'Programme Lead — Digital Agriculture', 'DAS'),
  ('OFFICIAL', 'functional', 'OFFICIAL', null),
  ('CERTIFIED TRUE COPY', 'functional', 'CERTIFIED TRUE COPY', null),
  ('ISSUED', 'functional', 'ISSUED', null),
  ('VERIFIED', 'functional', 'VERIFIED', null),
  ('PAID', 'functional', 'PAID', null),
  ('RECEIVED', 'functional', 'RECEIVED', null),
  ('APPROVED', 'functional', 'APPROVED', null),
  ('PROVISIONAL', 'functional', 'PROVISIONAL', null),
  ('SUPERSEDED', 'functional', 'SUPERSEDED', null),
  ('REVOKED', 'functional', 'REVOKED', null),
  ('VOID', 'functional', 'VOID', null),
  ('SPECIMEN', 'functional', 'SPECIMEN', null),
  ('CONFIDENTIAL', 'functional', 'CONFIDENTIAL', null),
  ('EXEMPT', 'functional', 'EXEMPT', null),
  ('DRAFT', 'functional', 'DRAFT', null)
on conflict (code) do nothing;

-- The seven colours and the three type families, read from data (D86, D98).
insert into credentials.brand_tokens (token_key, value, kind)
values
  ('colour.navy', '#102A72', 'colour'),
  ('colour.blue', '#035DF7', 'colour'),
  ('colour.sky', '#067FF2', 'colour'),
  ('colour.teal', '#03C9CA', 'colour'),
  ('colour.purple', '#780AFA', 'colour'),
  ('colour.green', '#0A6B3A', 'colour'),
  ('colour.indigo', '#3A31F8', 'colour'),
  ('type.body', 'Inter', 'type'),
  ('type.display', 'Inter Display', 'type'),
  ('type.certificate', 'Lora', 'type'),
  ('size.a4', '210x297mm', 'size')
on conflict (token_key) do nothing;

-- One template per document type, published from the pack (D99).
insert into credentials.templates (code, document_type, version, body_ref, merge_fields, status, published_at)
select upper(dm.document_type::text), dm.document_type, 1,
       'templates/' || dm.document_type::text || '.html',
       jsonb_build_array('holder', 'reference', 'issued_at', 'qr', 'stamps', 'data'),
       'published', now()
  from credentials.document_marks dm
on conflict (code, version) do nothing;

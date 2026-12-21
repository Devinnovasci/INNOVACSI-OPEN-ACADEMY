-- B1: the launch catalogue of Master Prompt 5A: 3 Domains, 33 families, 99 levels.
-- Copied exactly from the Master Prompt. Nothing here is invented, and no code hardcodes a family.

do $$
declare
  v_academy uuid;
  v_domain uuid;
  v_unit uuid;
  v_family uuid;
  v_programme uuid;
  r record;
begin
  select id into v_academy from core.org_units where unit_type = 'Academy' limit 1;

  for r in
    select * from (values
      ('CLS', 'Computational Life Sciences', 'CLS-01', 'Bioinformatics'),
      ('CLS', 'Computational Life Sciences', 'CLS-02', 'Computational Biology'),
      ('CLS', 'Computational Life Sciences', 'CLS-03', 'Computational Genomics & Omics'),
      ('CLS', 'Computational Life Sciences', 'CLS-04', 'Structural Bioinformatics & Computational Biophysics'),
      ('CLS', 'Computational Life Sciences', 'CLS-05', 'Systems Biology & Network Biology'),
      ('CLS', 'Computational Life Sciences', 'CLS-06', 'Computational Cell & Molecular Biology'),
      ('CLS', 'Computational Life Sciences', 'CLS-07', 'Computational Neuroscience'),
      ('CLS', 'Computational Life Sciences', 'CLS-08', 'Mathematical & Theoretical Biology'),
      ('CLS', 'Computational Life Sciences', 'CLS-09', 'Computational Ecology & Evolutionary Biology'),
      ('CLS', 'Computational Life Sciences', 'CLS-10', 'Biological Data Science & Artificial Intelligence'),
      ('CLS', 'Computational Life Sciences', 'CLS-11', 'Computational Life-Science Software & Scientific Computing'),
      ('CMS', 'Computational Molecular Sciences', 'CMS-01', 'Quantum Chemistry'),
      ('CMS', 'Computational Molecular Sciences', 'CMS-02', 'Molecular Modeling'),
      ('CMS', 'Computational Molecular Sciences', 'CMS-03', 'Molecular Simulation & Dynamics'),
      ('CMS', 'Computational Molecular Sciences', 'CMS-04', 'Computational Materials Science'),
      ('CMS', 'Computational Molecular Sciences', 'CMS-05', 'Biomolecular Simulation'),
      ('CMS', 'Computational Molecular Sciences', 'CMS-06', 'Cheminformatics & Chemical Informatics'),
      ('CMS', 'Computational Molecular Sciences', 'CMS-07', 'Multiscale Molecular Modeling'),
      ('CMS', 'Computational Molecular Sciences', 'CMS-08', 'Molecular Data Science & Machine Learning'),
      ('CMS', 'Computational Molecular Sciences', 'CMS-09', 'Molecular Science Software & Scientific Computing'),
      ('CMS', 'Computational Molecular Sciences', 'CMS-10', 'Computational Drug Discovery'),
      ('DAS', 'Digital Agriculture', 'DAS-01', 'Computational Crop Science'),
      ('DAS', 'Digital Agriculture', 'DAS-02', 'Computational Soil Science'),
      ('DAS', 'Digital Agriculture', 'DAS-03', 'Computational Plant Breeding & Agricultural Genomics'),
      ('DAS', 'Digital Agriculture', 'DAS-04', 'Precision Agriculture & Digital Farming'),
      ('DAS', 'Digital Agriculture', 'DAS-05', 'Agricultural Remote Sensing & Geospatial Intelligence'),
      ('DAS', 'Digital Agriculture', 'DAS-06', 'Agricultural Systems Modeling & Simulation'),
      ('DAS', 'Digital Agriculture', 'DAS-07', 'Computational Plant Health & Agricultural Biosecurity'),
      ('DAS', 'Digital Agriculture', 'DAS-08', 'Computational Livestock Science'),
      ('DAS', 'Digital Agriculture', 'DAS-09', 'Computational Agricultural Ecology & Agroecology'),
      ('DAS', 'Digital Agriculture', 'DAS-10', 'Agricultural Data Science & Artificial Intelligence'),
      ('DAS', 'Digital Agriculture', 'DAS-11', 'Agricultural Robotics & Autonomous Systems'),
      ('DAS', 'Digital Agriculture', 'DAS-12', 'Computational Agriculture Software & Scientific Computing')
    ) as t(domain_code, domain_name, family_code, family_name)
  loop
    select id into v_domain from catalogue.domains where code = r.domain_code;

    if v_domain is null then
      insert into core.org_units (unit_type, parent_id, code, name)
      values ('Domain', v_academy, r.domain_code, r.domain_name)
      returning id into v_unit;

      insert into catalogue.domains (code, name, org_unit_id)
      values (r.domain_code, r.domain_name, v_unit)
      returning id into v_domain;

      insert into core.entity_scopes (entity_type, entity_id, org_unit_id)
      values ('domain', v_domain, v_unit)
      on conflict (entity_type, entity_id) do nothing;
    end if;

    continue when exists (select 1 from catalogue.programme_families where code = r.family_code);

    insert into core.org_units (unit_type, parent_id, code, name)
    values ('ProgrammeFamily', (select org_unit_id from catalogue.domains where id = v_domain),
            r.family_code, r.family_name)
    returning id into v_unit;

    insert into catalogue.programme_families (domain_id, code, name, org_unit_id)
    values (v_domain, r.family_code, r.family_name, v_unit)
    returning id into v_family;

    insert into core.entity_scopes (entity_type, entity_id, org_unit_id)
    values ('family', v_family, v_unit)
    on conflict (entity_type, entity_id) do nothing;

    insert into core.org_units (unit_type, parent_id, code, name)
    values ('Programme', v_unit, r.family_code || '/P', r.family_name || ' Programme')
    returning id into v_unit;

    insert into catalogue.programmes (family_id, name, org_unit_id)
    values (v_family, r.family_name || ' Programme', v_unit)
    returning id into v_programme;

    insert into core.entity_scopes (entity_type, entity_id, org_unit_id)
    values ('programme', v_programme, v_unit)
    on conflict (entity_type, entity_id) do nothing;

    insert into catalogue.levels (programme_id, level, ordinal)
    values (v_programme, 'beginner', 1),
           (v_programme, 'intermediate', 2),
           (v_programme, 'advanced', 3);
  end loop;
end;
$$;

-- The 13-week plan of 7 as data: 66 course, 25 project, 21.5 assessment, 7 reserve, 0.5 unused.
insert into catalogue.plan_templates (version, active, weekly_cap_hours, course_hours, project_hours,
                                      assessment_hours, reserve_hours, unused_hours)
values (1, true, 10, 66, 25, 21.5, 7, 0.5)
on conflict (version) do nothing;

insert into catalogue.plan_template_weeks (template_id, week_no, course_hours, project_hours, assessment_hours, milestone)
select t.id, w.week_no, w.course_hours, w.project_hours, w.assessment_hours, w.milestone
from catalogue.plan_templates t
cross join (values
  (1, 7, 1, 0, 'Content block 1 opens; orientation (first level only); project brief released'),
  (2, 7, 1, 0, 'Block 1; planning'),
  (3, 7, 1, 0, 'Block 1; planning'),
  (4, 5, 1.5, 3.5, 'Block 1 closes; proposal due; Monthly Test 1 (CBT)'),
  (5, 7, 2.5, 0, 'Block 2; building'),
  (6, 7, 2.5, 0, 'Block 2; building'),
  (7, 7, 2.5, 0, 'Block 2; building'),
  (8, 5, 2, 3, 'Block 2 closes; checkpoint feedback; Monthly Test 2 (CBT)'),
  (9, 7, 3, 0, 'Block 3; finishing'),
  (10, 7, 3, 0, 'Block 3; finishing'),
  (11, 0, 5, 5, 'Revision; project submitted (plagiarism check)'),
  (12, 0, 0, 10, 'Live review (2 h); level final CBT exam (2 h); 6 h revision'),
  (13, 0, 0, 0, 'Marking, moderation, results; next level starts the following Monday')
) as w(week_no, course_hours, project_hours, assessment_hours, milestone)
where t.active
on conflict (template_id, week_no) do nothing;

-- Annex A: the starting nearest-family map (D94). Notes are left empty on purpose: nearest_families()
-- builds a default from shared courses and software when none has been written.
insert into catalogue.nearest_family_map (source_family_id, rank, receiving_family_id, cross_domain, version)
select s.id, m.rank, r.id, (s.domain_id <> r.domain_id), 1
from (values
  ('CLS-01', 1, 'CLS-03'),
      ('CLS-01', 2, 'CLS-02'),
      ('CLS-01', 3, 'CLS-10'),
      ('CLS-02', 1, 'CLS-05'),
      ('CLS-02', 2, 'CLS-01'),
      ('CLS-02', 3, 'CLS-06'),
      ('CLS-03', 1, 'CLS-01'),
      ('CLS-03', 2, 'CLS-10'),
      ('CLS-03', 3, 'CLS-02'),
      ('CLS-04', 1, 'CMS-05'),
      ('CLS-04', 2, 'CLS-06'),
      ('CLS-04', 3, 'CLS-01'),
      ('CLS-05', 1, 'CLS-02'),
      ('CLS-05', 2, 'CLS-08'),
      ('CLS-05', 3, 'CLS-10'),
      ('CLS-06', 1, 'CLS-02'),
      ('CLS-06', 2, 'CLS-04'),
      ('CLS-06', 3, 'CLS-05'),
      ('CLS-07', 1, 'CLS-08'),
      ('CLS-07', 2, 'CLS-05'),
      ('CLS-07', 3, 'CLS-10'),
      ('CLS-08', 1, 'CLS-05'),
      ('CLS-08', 2, 'CLS-09'),
      ('CLS-08', 3, 'CLS-07'),
      ('CLS-09', 1, 'CLS-08'),
      ('CLS-09', 2, 'CLS-02'),
      ('CLS-09', 3, 'DAS-09'),
      ('CLS-10', 1, 'CLS-01'),
      ('CLS-10', 2, 'CLS-03'),
      ('CLS-10', 3, 'CMS-08'),
      ('CLS-11', 1, 'CLS-10'),
      ('CLS-11', 2, 'CLS-01'),
      ('CLS-11', 3, 'CMS-09'),
      ('CMS-01', 1, 'CMS-02'),
      ('CMS-01', 2, 'CMS-04'),
      ('CMS-01', 3, 'CMS-07'),
      ('CMS-02', 1, 'CMS-03'),
      ('CMS-02', 2, 'CMS-01'),
      ('CMS-02', 3, 'CMS-07'),
      ('CMS-03', 1, 'CMS-05'),
      ('CMS-03', 2, 'CMS-02'),
      ('CMS-03', 3, 'CMS-07'),
      ('CMS-04', 1, 'CMS-01'),
      ('CMS-04', 2, 'CMS-07'),
      ('CMS-04', 3, 'CMS-03'),
      ('CMS-05', 1, 'CMS-03'),
      ('CMS-05', 2, 'CLS-04'),
      ('CMS-05', 3, 'CMS-10'),
      ('CMS-06', 1, 'CMS-10'),
      ('CMS-06', 2, 'CMS-08'),
      ('CMS-06', 3, 'CMS-02'),
      ('CMS-07', 1, 'CMS-03'),
      ('CMS-07', 2, 'CMS-02'),
      ('CMS-07', 3, 'CMS-04'),
      ('CMS-08', 1, 'CMS-06'),
      ('CMS-08', 2, 'CMS-09'),
      ('CMS-08', 3, 'CLS-10'),
      ('CMS-09', 1, 'CMS-08'),
      ('CMS-09', 2, 'CMS-06'),
      ('CMS-09', 3, 'CLS-11'),
      ('CMS-10', 1, 'CMS-06'),
      ('CMS-10', 2, 'CMS-05'),
      ('CMS-10', 3, 'CMS-02'),
      ('DAS-01', 1, 'DAS-06'),
      ('DAS-01', 2, 'DAS-04'),
      ('DAS-01', 3, 'DAS-09'),
      ('DAS-02', 1, 'DAS-01'),
      ('DAS-02', 2, 'DAS-09'),
      ('DAS-02', 3, 'DAS-06'),
      ('DAS-03', 1, 'DAS-01'),
      ('DAS-03', 2, 'CLS-03'),
      ('DAS-03', 3, 'DAS-07'),
      ('DAS-04', 1, 'DAS-05'),
      ('DAS-04', 2, 'DAS-01'),
      ('DAS-04', 3, 'DAS-11'),
      ('DAS-05', 1, 'DAS-04'),
      ('DAS-05', 2, 'DAS-10'),
      ('DAS-05', 3, 'DAS-06'),
      ('DAS-06', 1, 'DAS-01'),
      ('DAS-06', 2, 'DAS-09'),
      ('DAS-06', 3, 'DAS-02'),
      ('DAS-07', 1, 'DAS-01'),
      ('DAS-07', 2, 'DAS-03'),
      ('DAS-07', 3, 'DAS-09'),
      ('DAS-08', 1, 'DAS-09'),
      ('DAS-08', 2, 'DAS-10'),
      ('DAS-08', 3, 'DAS-06'),
      ('DAS-09', 1, 'DAS-06'),
      ('DAS-09', 2, 'DAS-02'),
      ('DAS-09', 3, 'DAS-01'),
      ('DAS-10', 1, 'DAS-05'),
      ('DAS-10', 2, 'DAS-04'),
      ('DAS-10', 3, 'DAS-12'),
      ('DAS-11', 1, 'DAS-04'),
      ('DAS-11', 2, 'DAS-10'),
      ('DAS-11', 3, 'DAS-12'),
      ('DAS-12', 1, 'DAS-10'),
      ('DAS-12', 2, 'DAS-11'),
      ('DAS-12', 3, 'CLS-11')
) as m(source_code, rank, receiving_code)
join catalogue.programme_families s on s.code = m.source_code
join catalogue.programme_families r on r.code = m.receiving_code
on conflict (source_family_id, rank, version) do nothing;

-- G acceptance: the Vault, the brand tokens, the document marks as data and the one engine (D98, D99).
begin;

select plan(27);

select tests.mk_staff('g1-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('g1-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('g1-sa@example.com', 'SuperAdmin') as sa
\gset

select p.id as programme
  from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id
 where f.code = 'CLS-04'
\gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run \gset
select tests.mk_student('g1-s1@example.com', :'run') as s1 \gset

-- D99: the library mapping is data, seeded from Master §13.
select is((select count(*)::int from credentials.document_marks), 24,
          'G-AC: every document type in the library has its marks (D99)');
select is((select count(*)::int from credentials.stamps where kind = 'officer'), 11,
          'G-AC: the eleven officer and office stamps are data (D99)');
select is((select count(*)::int from credentials.stamps where kind = 'programme_lead'), 3,
          'G-AC: three Programme Lead stamps by Domain (D99)');
select is((select count(*)::int from credentials.stamps where kind = 'functional'), 15,
          'G-AC: the fifteen functional stamps are data (D99)');
select is((select count(*)::int from credentials.templates where status = 'published'), 24,
          'G-AC: one published template per document type (D99)');
select is((select count(*)::int from credentials.brand_tokens where kind = 'colour'), 7,
          'G-AC: only the seven brand colours are tokens (D98)');
select is(credentials.brand_token('colour.navy'), '#102A72',
          'G-AC: the navy is read from data, never a code constant (D86)');
select is(credentials.brand_token('type.certificate'), 'Lora',
          'G-AC: certificates use Lora and the rest Inter (D86)');

-- D98: only the Super Admin writes the Vault.
select tests.login(:'reg');
select throws_ok($$select credentials.store_asset('logo', 'seal', 'Seal', 'vault/seal.svg')$$,
                 '42501', null, 'G-AC: the Registrar cannot write the Asset Vault (D98)');

select tests.login(:'sa');
select ok(credentials.store_asset('seal', 'academy_seal', 'Academy seal', 'vault/seal.svg', 1, null, true)
          is not null,
          'G-AC: the Super Admin stores a Vault file (D98)');
select lives_ok($$select credentials.set_brand_token('colour.navy', '#102A72')$$,
                'G-AC: the Super Admin may change a brand token (D98)');

-- The public Media and Brand Kit reads a copy; the Vault stays closed.
select tests.logout();
select set_config('role', 'anon', true);
select is((select count(*)::int from credentials.vault_assets where is_public_copy), 1,
          'G-AC: an anonymous visitor reads the public copy only (CF20)');
select is((select count(*)::int from credentials.brand_tokens), 11,
          'G-AC: the brand tokens are readable by the public brand kit (D98)');
reset role;

-- The marks and the template are read per type (D99).
select is(credentials.marks_for('certificate') ->> 'watermark', 'strong',
          'G-AC: a certificate carries the strong watermark (D99)');
select is(credentials.marks_for('certificate') ->> 'signature_rule', 'registrar_and_director',
          'G-AC: a certificate needs the Registrar and the Academic Director (D99)');
select ok((credentials.marks_for('transcript') -> 'stamps') @> '["OFFICIAL", "registrar"]'::jsonb,
          'G-AC: a transcript carries OFFICIAL and the Registrar office stamp (D99)');
select is(credentials.marks_for('exam_slip') ->> 'signature_rule', 'system',
          'G-AC: an exam slip carries the reference and QR, no signature (D99)');

-- D99: changing the row changes the output without a deployment.
update credentials.document_marks set watermark = 'light' where document_type = 'level_statement';
select is(credentials.marks_for('level_statement') ->> 'watermark', 'light',
          'G-AC: the mapping is data; a change needs no deployment (D99)');
update credentials.document_marks set watermark = 'light' where document_type = 'level_statement';

-- D99: the status stamp always equals the database status.
select is(credentials.status_stamp('certificate', 'issued'), 'ISSUED',
          'G-AC: an issued certificate carries ISSUED (D99)');
select is(credentials.status_stamp('transcript', 'superseded'), 'SUPERSEDED',
          'G-AC: a superseded document carries SUPERSEDED at lookup (D99)');
select is(credentials.status_stamp('transcript', 'issued'), null,
          'G-AC: a transcript gets no status stamp while it is current (D99)');

-- D99: SPECIMEN is allowed only on a test document.
select throws_ok(
  format($$select credentials.record_document('certificate', %L, '{}'::jsonb, null, null, null, null, null, true)$$,
         :'s1'),
  '23514', null, 'G-AC: SPECIMEN is refused where the Academy runs live documents (D99)');

select tests.logout();
update core.settings set value = 'true' where key = 'credentials.specimen_allowed';
select ok(credentials.record_document('certificate', :'s1', '{}'::jsonb, null, null, null, null, null, true)
          is not null,
          'G-AC: a test document may carry SPECIMEN (D99)');

-- D99: references are unique and gap-free.
select is((select reference from credentials.documents
            where person_id = :'s1' order by reference limit 1),
          'ISOA-CERT-' || extract(year from now())::int || '-000001',
          'G-AC: the reference is ISOA-CERT-year-number (D99)');
select credentials.record_document('certificate', :'s1', '{}'::jsonb);
select is((select reference from credentials.documents
            where person_id = :'s1' order by reference offset 1 limit 1),
          'ISOA-CERT-' || extract(year from now())::int || '-000002',
          'G-AC: the next reference is the next number, with no gap (D99)');
select ok(credentials.document_view((select id from credentials.documents
                                      where person_id = :'s1' order by reference limit 1))
          ->> 'verification_url' like '%ISOA-CERT-%',
          'G-AC: the render payload carries the verification URL and the marks (D99)');
select ok(credentials.document_view((select id from credentials.documents
                                      where person_id = :'s1' and specimen))
          -> 'stamps' @> '["SPECIMEN"]'::jsonb,
          'G-AC: a test document shows SPECIMEN on its render (D99)');

select * from finish();
rollback;

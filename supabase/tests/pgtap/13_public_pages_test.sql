-- pgTAP tests for the public website read model.
-- Every public page is data-rendered, every block names an approved
-- content.data_keys value, and a data page refuses editorial copy.
BEGIN;
SELECT no_plan();

-- ============================================================
-- APPROVED KEYS
-- ============================================================
SELECT ok(EXISTS (SELECT 1 FROM content.data_keys WHERE key = 'fees'),
  'fees is an approved data key');
SELECT ok(EXISTS (SELECT 1 FROM content.data_keys WHERE key = 'dates'),
  'dates is an approved data key');
SELECT ok(EXISTS (SELECT 1 FROM content.data_keys WHERE key = 'catalogue'),
  'catalogue is an approved data key');
SELECT ok(EXISTS (SELECT 1 FROM content.data_keys WHERE key = 'verification'),
  'verification is an approved data key');
SELECT ok(EXISTS (SELECT 1 FROM content.data_keys WHERE key = 'timetable'),
  'timetable is an approved data key');
SELECT ok(EXISTS (SELECT 1 FROM content.data_keys WHERE key = 'entry_requirements'),
  'entry_requirements is an approved data key');
SELECT ok(EXISTS (SELECT 1 FROM content.data_keys WHERE key = 'scholarships'),
  'scholarships is an approved data key');
SELECT ok(EXISTS (SELECT 1 FROM content.data_keys WHERE key = 'legal'),
  'legal is an approved data key');
SELECT ok(EXISTS (SELECT 1 FROM content.data_keys WHERE key = 'contact'),
  'contact is an approved data key');

-- ============================================================
-- READ MODELS
-- ============================================================
SELECT has_table('admissions', 'entry_requirements', 'entry requirements are stored as data');
SELECT has_view('api', 'public_entry_requirements', 'entry requirements have a public read model');
SELECT has_view('api', 'public_scholarships', 'scholarships have a public read model');
SELECT has_view('api', 'public_intakes', 'intake windows have a public read model');
SELECT has_view('api', 'public_timetable', 'the timetable has a public read model');
SELECT has_view('api', 'public_contact', 'contact details have a public read model');
SELECT has_column('api', 'public_pages', 'is_data_rendered',
  'the public page read model exposes the data-rendered flag');

SELECT is((SELECT count(*) FROM api.public_catalogue), 99::bigint,
  'the public catalogue returns every active level');
SELECT is((SELECT count(*) FROM api.public_fees), 6::bigint,
  'the public fee schedule returns three levels in two currencies');
SELECT cmp_ok((SELECT count(*) FROM api.public_entry_requirements), '>=', 9::bigint,
  'every level has seeded entry requirements');
SELECT is((SELECT count(*) FROM api.public_scholarships), 2::bigint,
  'the public scholarship catalogue returns the two seeded awards');
SELECT is((SELECT count(*) FROM api.public_intakes), 2::bigint,
  'the public intake read model returns the two open intakes');
SELECT is((SELECT count(*) FROM api.public_contact), 2::bigint,
  'the public contact read model returns the seeded contact rows');

-- ============================================================
-- PUBLISHED PAGES
-- ============================================================
SELECT is((SELECT count(*) FROM content.pages
           WHERE slug IN ('programmes','fees','intakes','scholarships','admission',
                          'contact','terms','privacy','cookies')
             AND status = 'published'), 9::bigint,
  'all nine public pages are published');

SELECT is((SELECT count(*) FROM content.pages
           WHERE slug IN ('programmes','fees','intakes','scholarships','admission',
                          'contact','terms','privacy','cookies')
             AND is_data_rendered), 9::bigint,
  'all nine public pages are data-rendered');

SELECT is((SELECT count(*) FROM content.blocks b
           JOIN content.pages p ON p.id = b.page_id
           WHERE p.slug IN ('programmes','fees','intakes','scholarships','admission',
                            'contact','terms','privacy','cookies')
             AND b.source <> 'data'), 0::bigint,
  'no public page carries an editorial block');

SELECT is((SELECT count(*) FROM content.blocks b
           JOIN content.pages p ON p.id = b.page_id
           WHERE p.slug IN ('programmes','fees','intakes','scholarships','admission',
                            'contact','terms','privacy','cookies')
             AND (b.data_key IS NULL OR NOT EXISTS (
               SELECT 1 FROM content.data_keys k WHERE k.key = b.data_key))), 0::bigint,
  'every public page block names an approved data key');

SELECT ok(EXISTS (SELECT 1 FROM content.blocks b
                  JOIN content.pages p ON p.id = b.page_id
                  WHERE p.slug = 'fees' AND b.data_key = 'fees'),
  'the fees page renders the fees data key');
SELECT ok(EXISTS (SELECT 1 FROM content.blocks b
                  JOIN content.pages p ON p.id = b.page_id
                  WHERE p.slug = 'programmes' AND b.data_key = 'catalogue'),
  'the programmes page renders the catalogue data key');
SELECT ok(EXISTS (SELECT 1 FROM content.blocks b
                  JOIN content.pages p ON p.id = b.page_id
                  WHERE p.slug = 'admission' AND b.data_key = 'entry_requirements'),
  'the admission page renders the entry requirements data key');

-- ============================================================
-- DATA PAGES REFUSE EDITORIAL OVERRIDES
-- ============================================================
SELECT throws_ok($$
  INSERT INTO content.blocks (page_id, position, kind, source, body)
  SELECT id, 99, 'rich_text', 'editorial', 'Override the fee with a cheaper number'
  FROM content.pages WHERE slug = 'fees'
$$, '23514', NULL, 'a data-rendered page refuses editorial copy');

SELECT throws_ok($$
  INSERT INTO content.blocks (page_id, position, kind, source, data_key, body)
  SELECT id, 98, 'data', 'data', 'not_an_approved_key', NULL
  FROM content.pages WHERE slug = 'fees'
$$, '23514', NULL, 'a data block must name an approved key');

-- ============================================================
-- NOTICE LINKS
-- ============================================================
SELECT lives_ok($$
  SELECT notice.assert_safe_text('Read more at https://innovasci-open-academy.vercel.app/notices')
$$, 'notices may link to a Vercel deployment host');

SELECT throws_ok($$
  SELECT notice.assert_safe_text('Read more at https://evil.example.com/phish')
$$, '23514', NULL, 'notices reject a link outside the Academy hosts');

SELECT throws_ok($$
  SELECT notice.assert_safe_text('Read more at https://evil.vercel.app/phish')
$$, '23514', NULL, 'notices reject an unrelated Vercel host');

SELECT * FROM finish();
ROLLBACK;

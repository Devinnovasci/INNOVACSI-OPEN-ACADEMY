import test from 'node:test';
import assert from 'node:assert/strict';
import {
  APPROVED_DATA_KEYS,
  contactValue,
  formatDate,
  formatDateTime,
  formatMoney,
  groupCatalogue,
  groupIntakes,
  isApprovedDataKey,
  levelLabel,
  settingText,
  sortByStart,
  summariseEligibility,
} from './publicContent.mjs';

test('the approved data keys are the only renderable keys', () => {
  assert.deepEqual(APPROVED_DATA_KEYS, [
    'fees',
    'dates',
    'catalogue',
    'verification',
    'timetable',
    'entry_requirements',
    'scholarships',
    'legal',
    'contact',
  ]);
  assert.equal(isApprovedDataKey('fees'), true);
  assert.equal(isApprovedDataKey('editorial'), false);
  assert.equal(isApprovedDataKey(null), false);
});

test('fees render from minor units in Naira and Dollars', () => {
  assert.equal(formatMoney(5000000, 'NGN'), '₦50,000');
  assert.equal(formatMoney(6000, 'USD'), '$60');
  assert.equal(formatMoney(12345, 'USD'), '$123.45');
  assert.equal(formatMoney(0, 'NGN'), '₦0');
  assert.equal(formatMoney(null, 'NGN'), '—');
});

test('dates never shift and timestamps use West Africa Time', () => {
  assert.equal(formatDate('2027-07-05'), '5 Jul 2027');
  assert.equal(formatDateTime('2027-04-15T09:00:00Z'), '15 Apr 2027, 10:00 WAT');
  assert.equal(formatDate(null), '—');
});

test('the catalogue groups by domain and family, in level order', () => {
  const grouped = groupCatalogue([
    {
      domain_code: 'DAS',
      domain_name: 'Digital Agriculture',
      family_code: 'CROP',
      family_name: 'Crop Science',
      level: 'advanced',
      level_order: 3,
      weeks: 13,
    },
    {
      domain_code: 'CLS',
      domain_name: 'Computational Life Sciences',
      family_code: 'BIO',
      family_name: 'Bioinformatics',
      level: 'beginner',
      level_order: 1,
      weeks: 13,
    },
    {
      domain_code: 'DAS',
      domain_name: 'Digital Agriculture',
      family_code: 'CROP',
      family_name: 'Crop Science',
      level: 'beginner',
      level_order: 1,
      weeks: 13,
    },
  ]);

  assert.equal(grouped.length, 2);
  assert.equal(grouped[0].code, 'CLS');
  assert.equal(grouped[1].families[0].code, 'CROP');
  assert.deepEqual(
    grouped[1].families[0].levels.map(level => level.level),
    ['beginner', 'advanced']
  );
});

test('intakes group by intake and count each status', () => {
  const grouped = groupIntakes([
    {
      intake_id: 'i1',
      intake_label: 'July 2027',
      intake_starts_on: '2027-07-05',
      applications_open_on: '2027-03-01',
      family_code: 'BIO',
      family_name: 'Bioinformatics',
      domain_code: 'CLS',
      status: 'Open',
    },
    {
      intake_id: 'i1',
      intake_label: 'July 2027',
      intake_starts_on: '2027-07-05',
      applications_open_on: '2027-03-01',
      family_code: 'CROP',
      family_name: 'Crop Science',
      domain_code: 'DAS',
      status: 'Consolidated',
    },
  ]);

  assert.equal(grouped.length, 1);
  assert.equal(grouped[0].label, 'July 2027');
  assert.deepEqual(grouped[0].counts, { Open: 1, Consolidated: 1 });
  assert.deepEqual(
    grouped[0].families.map(family => family.name),
    ['Bioinformatics', 'Crop Science']
  );
});

test('scholarship eligibility is readable', () => {
  assert.equal(
    summariseEligibility({ max_household_income_ngn: 1200000 }),
    'Maximum household income: ₦1,200,000'
  );
  assert.equal(
    summariseEligibility({ min_previous_result_pct: 80 }),
    'Minimum previous result: 80%'
  );
  assert.equal(summariseEligibility(null), '');
});

test('settings values and contact rows are read without markup', () => {
  assert.equal(settingText('hello@example.org'), 'hello@example.org');
  assert.equal(settingText(42), '42');
  assert.equal(
    contactValue([{ key: 'academy.contact.email', value: 'hello@example.org' }], 'email'),
    'hello@example.org'
  );
  assert.equal(contactValue([], 'email'), '');
});

test('timetable rows sort by start time and levels have labels', () => {
  const sorted = sortByStart([
    { id: 'b', starts_at: '2027-07-12T09:00:00Z' },
    { id: 'a', starts_at: '2027-07-05T09:00:00Z' },
  ]);
  assert.deepEqual(
    sorted.map(row => row.id),
    ['a', 'b']
  );
  assert.equal(levelLabel('intermediate'), 'Intermediate');
  assert.equal(levelLabel(null), '');
});

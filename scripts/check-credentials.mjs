#!/usr/bin/env node
// SM-G guard: the document engine, verification and asset vault stay safe.
import { readFileSync } from 'node:fs';

const migration = readFileSync('supabase/migrations/0009_credentials_documents.sql', 'utf8');
const seed = readFileSync('supabase/seed/0006_credentials.sql', 'utf8');

const required = [
  /CREATE OR REPLACE FUNCTION credentials\.issue_document/,
  /CREATE OR REPLACE FUNCTION credentials\.sign_document/,
  /CREATE OR REPLACE FUNCTION credentials\.reissue_document/,
  /CREATE OR REPLACE FUNCTION credentials\.verification_lookup/,
  /CREATE OR REPLACE FUNCTION credentials\.required_signers/,
  /CREATE OR REPLACE FUNCTION credentials\.assert_no_degree/,
  /CREATE OR REPLACE FUNCTION credentials\.record_asset/,
  /CREATE TABLE (?:IF NOT EXISTS )?credentials\.stamp_codes/,
  /CREATE TABLE (?:IF NOT EXISTS )?credentials\.document_marks/,
  /CREATE TABLE (?:IF NOT EXISTS )?credentials\.vault_assets/,
  /CREATE TABLE (?:IF NOT EXISTS )?credentials\.portfolio_items/,
  /CREATE TABLE (?:IF NOT EXISTS )?credentials\.badges/,
];
const missing = required.filter((re) => !re.test(migration));

const problems = [];
if (missing.length) problems.push(...missing.map((re) => `missing ${re}`));
if (!/p_reference/.test(migration)) problems.push('verification must take a reference, not a name');
if (/FUNCTION credentials\.[a-z_]*search/i.test(migration)) problems.push('verification must not offer name search');
if (/private_key\s+(text|bytea)/i.test(migration)) problems.push('a private key must never be stored');
if (!/certificate/.test(migration) || !/transcript/.test(migration)) problems.push('certificate and transcript rules are missing');
if (!/status = 'issued'/.test(migration)) problems.push('an unsigned certificate must not be issued');
if (!/stamp/i.test(seed) || !/template/i.test(seed)) problems.push('stamps and templates are not seeded');
if (!/GRANT SELECT ON api\.my_issued_documents/.test(migration)) problems.push('the holder document view is not exposed through api');

if (problems.length) {
  console.error('SM-G credentials guard failed:');
  for (const p of problems) console.error(' - ' + p);
  process.exit(1);
}
console.log('SM-G credentials guard passed.');

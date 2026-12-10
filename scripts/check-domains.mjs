#!/usr/bin/env node
// Guard: the deployable source has no dependency on the retired custom domain.
// Until the zone is delegated to Vercel, every deployment is reached at its
// *.vercel.app URL, supplied by Vercel as VERCEL_PROJECT_PRODUCTION_URL.
import { readFileSync, readdirSync, statSync, existsSync } from 'node:fs';
import { join, relative } from 'node:path';

const RETIRED_HOST = 'innovasciopenacademy.com.ng';
const SCAN_ROOTS = ['apps', 'packages', 'scripts'];
const SCAN_FILES = ['.env.example', 'vercel.json', 'supabase/config.toml'];
const SKIP_DIRS = new Set(['node_modules', '.next', '.turbo', 'dist', 'coverage']);
const SKIP_FILES = new Set(['scripts/check-domains.mjs']);

const problems = [];

function walk(dir) {
  if (!existsSync(dir)) return [];
  return readdirSync(dir).flatMap(name => {
    if (SKIP_DIRS.has(name)) return [];
    const path = join(dir, name);
    return statSync(path).isDirectory() ? walk(path) : [path];
  });
}

const files = [...SCAN_ROOTS.flatMap(walk), ...SCAN_FILES.filter(file => existsSync(file))].filter(
  file => !SKIP_FILES.has(file)
);

for (const file of files) {
  if (!/\.(ts|tsx|js|jsx|mjs|cjs|json|toml|md|example)$/.test(file)) continue;
  const text = readFileSync(file, 'utf8');
  if (!text.includes(RETIRED_HOST)) continue;
  text.split('\n').forEach((line, index) => {
    if (line.includes(RETIRED_HOST)) {
      problems.push(`${relative('.', file)}:${index + 1} still references ${RETIRED_HOST}`);
    }
  });
}

const manifest = JSON.parse(readFileSync('vercel.json', 'utf8'));
if (manifest.alias) problems.push('vercel.json still declares a custom alias');
if (manifest.domains) problems.push('vercel.json still declares custom domains');

if (problems.length) {
  console.error('Domain guard failed:');
  for (const problem of problems) console.error(' - ' + problem);
  process.exit(1);
}

console.log('Domain guard passed.');

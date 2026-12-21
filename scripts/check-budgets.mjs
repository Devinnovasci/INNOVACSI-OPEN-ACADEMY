#!/usr/bin/env node
/**
 * J §10 and §12: the initial JavaScript budgets are settings, not opinions. This reads the home
 * page's own build manifest, so it measures what a first visit downloads, and compares it with
 * the budget held in the settings seed.
 */
import { readFileSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import { gzipSync } from 'node:zlib';

const ROOT = new URL('..', import.meta.url).pathname;
const settings = readFileSync(join(ROOT, 'supabase/seed/121_platform_settings.sql'), 'utf8');

function budget(key, fallback) {
  const match = settings.match(new RegExp(`'${key}',\\s*'(\\d+)'`));
  return match ? Number(match[1]) : fallback;
}

const apps = [
  { app: 'www', key: 'portal.js_budget_public_kb', fallback: 180 },
  { app: 'apply', key: 'portal.js_budget_public_kb', fallback: 180 },
  { app: 'verify', key: 'portal.js_budget_public_kb', fallback: 180 },
  { app: 'learn', key: 'portal.js_budget_learn_kb', fallback: 200 },
  { app: 'staff', key: 'portal.js_budget_learn_kb', fallback: 200 },
];

const failures = [];

for (const { app, key, fallback } of apps) {
  const dir = join(ROOT, 'apps', app, '.next');
  const manifestPath = join(dir, 'app-build-manifest.json');
  if (!existsSync(manifestPath)) {
    console.log(`skip ${app}: no build output`);
    continue;
  }
  const manifest = JSON.parse(readFileSync(manifestPath, 'utf8'));
  const files = manifest.pages?.['/page'] ?? manifest.pages?.['/layout'] ?? [];
  let bytes = 0;
  for (const file of files) {
    const path = join(dir, file);
    if (!existsSync(path)) continue;
    bytes += gzipSync(readFileSync(path)).length;
  }
  const kb = bytes / 1024;
  const limit = budget(key, fallback);
  const pass = kb <= limit;
  console.log(`${pass ? 'ok  ' : 'FAIL'} ${app}: ${kb.toFixed(0)} KB of ${limit} KB (${key})`);
  if (!pass) failures.push(`${app} is ${kb.toFixed(0)} KB against a budget of ${limit} KB`);
}

if (failures.length > 0) {
  console.error(`Initial JavaScript over budget (J §10):\n  ${failures.join('\n  ')}`);
  process.exit(1);
}
console.log('JavaScript budgets: within target.');

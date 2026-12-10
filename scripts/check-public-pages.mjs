#!/usr/bin/env node
// Guard: every public link resolves, and every public page is composed from an
// approved content.data_keys value. A page that renders fees, dates or
// catalogue data may not carry its own copy of those values.
import { readFileSync, readdirSync, statSync, existsSync } from 'node:fs';
import { join, relative } from 'node:path';
import { APPROVED_DATA_KEYS } from '../apps/www/src/lib/publicContent.mjs';

const APP_DIR = 'apps/www/src/app';
const WWW_SRC = 'apps/www/src';
const REQUIRED_ROUTES = [
  '/programmes',
  '/fees',
  '/intakes',
  '/scholarships',
  '/admission',
  '/contact',
  '/terms',
  '/privacy',
  '/cookies',
];

const problems = [];

function walk(dir) {
  if (!existsSync(dir)) return [];
  return readdirSync(dir).flatMap(name => {
    const path = join(dir, name);
    return statSync(path).isDirectory() ? walk(path) : [path];
  });
}

function routePathFor(file) {
  const parts = relative(APP_DIR, file).split('/');
  parts.pop();
  if (parts.length === 0) return '/';
  return '/' + parts.filter(part => !/^\(.*\)$/.test(part)).join('/');
}

const pageFiles = walk(APP_DIR).filter(file => file.endsWith('/page.tsx'));
const routes = new Set(pageFiles.map(routePathFor));

const manifest = JSON.parse(readFileSync('vercel.json', 'utf8'));
const serviceRoutes = new Set(
  (manifest.rewrites ?? [])
    .map(rewrite => rewrite.source)
    .filter(source => source && !source.includes('(') && source !== '/(.*)')
);

function resolves(pathname) {
  if (routes.has(pathname)) return true;
  if (serviceRoutes.has(pathname)) return true;
  return [...routes].some(
    route =>
      route.includes('[') && new RegExp(`^${route.replace(/\[[^\]]+\]/g, '[^/]+')}$`).test(pathname)
  );
}

for (const route of REQUIRED_ROUTES) {
  if (!resolves(route)) problems.push(`required public route ${route} has no page`);
}

// Every internal href must land on a page or a routed service.
for (const file of walk(WWW_SRC).filter(file => /\.(tsx|ts)$/.test(file))) {
  const source = readFileSync(file, 'utf8');
  for (const match of source.matchAll(/href=["'](\/[^"'#?]*)/g)) {
    const href = match[1].replace(/\/$/, '') || '/';
    if (href.startsWith('/api/')) continue;
    if (!resolves(href)) problems.push(`${file} links to ${href}, which has no route`);
  }
}

// The approved keys are the union of the seeded keys and the public-page keys.
const keySources = ['supabase/seed/0007_comms.sql', 'supabase/migrations/0015_public_pages.sql'];
const seededKeys = new Set();
for (const file of keySources) {
  if (!existsSync(file)) {
    problems.push(`missing data-key source ${file}`);
    continue;
  }
  const sql = readFileSync(file, 'utf8');
  for (const block of sql.matchAll(/INSERT INTO content\.data_keys[\s\S]*?;/g)) {
    for (const match of block[0].matchAll(/\('([a-z_]+)'\s*,/g)) seededKeys.add(match[1]);
  }
}

for (const key of seededKeys) {
  if (!APPROVED_DATA_KEYS.includes(key)) {
    problems.push(`database data key ${key} is not in the site allowlist`);
  }
}
for (const key of APPROVED_DATA_KEYS) {
  if (!seededKeys.has(key)) {
    problems.push(`site data key ${key} is not seeded in content.data_keys`);
  }
}

// Every public page declares the keys it renders, and every key is approved.
for (const route of REQUIRED_ROUTES) {
  const file = join(APP_DIR, route.slice(1), 'page.tsx');
  if (!existsSync(file)) {
    problems.push(`${route} has no page.tsx`);
    continue;
  }
  const source = readFileSync(file, 'utf8');
  if (!source.includes('PublicPage')) {
    problems.push(`${route} does not render through PublicPage`);
  }
  const match = source.match(/defaultKeys=\{\[([^\]]*)\]\}/);
  if (!match) {
    problems.push(`${route} does not declare default data keys`);
    continue;
  }
  const keys = [...match[1].matchAll(/'([^']+)'/g)].map(item => item[1]);
  if (keys.length === 0) problems.push(`${route} declares no data keys`);
  for (const key of keys) {
    if (!APPROVED_DATA_KEYS.includes(key)) {
      problems.push(`${route} renders unapproved data key ${key}`);
    }
  }
}

// The site chrome and the homepage must link to every required public page.
const siteSource = walk(WWW_SRC)
  .filter(file => /\.(tsx|ts)$/.test(file))
  .map(file => readFileSync(file, 'utf8'))
  .join('\n');
for (const route of REQUIRED_ROUTES) {
  const linked = new RegExp(`href[:=]\\s*[\"']${route}[\"']`).test(siteSource);
  if (!linked) problems.push(`the site does not link to ${route}`);
}

if (problems.length) {
  console.error('Public page guard failed:');
  for (const problem of problems) console.error(' - ' + problem);
  process.exit(1);
}

console.log('Public page guard passed.');

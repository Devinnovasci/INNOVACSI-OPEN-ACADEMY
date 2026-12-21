#!/usr/bin/env node
/**
 * J §4 and §12: the static half of the accessibility rules. It cannot replace axe in a browser,
 * but it catches the failures that come from writing a page by hand: no heading, an image
 * without a text alternative, a form control without a label, a link that goes nowhere.
 */
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';

const ROOT = new URL('..', import.meta.url).pathname;
const problems = [];

function walk(path) {
  for (const entry of readdirSync(path)) {
    if (['node_modules', '.next', 'dist', 'build'].includes(entry)) continue;
    const full = join(path, entry);
    if (statSync(full).isDirectory()) walk(full);
    else if (full.endsWith('.tsx')) check(full);
  }
}

function check(file) {
  const text = readFileSync(file, 'utf8');
  const name = file.replace(ROOT, '');
  const isPage = file.endsWith('page.tsx');

  if (isPage) {
    const h1 =
      (text.match(/<h1[\s>]/g) ?? []).length + (text.match(/<PageHeader\b/g) ?? []).length;
    if (h1 !== 1) problems.push(`${name}: a page needs exactly one <h1> (found ${h1})`);
  }

  for (const match of text.matchAll(/<img\b[^>]*>/g)) {
    if (!/\balt=/.test(match[0])) problems.push(`${name}: an <img> without alt`);
  }

  for (const match of text.matchAll(/<(input|select|textarea)\b[^>]*>/g)) {
    const tag = match[0];
    if (/type="(hidden|submit|button)"/.test(tag)) continue;
    if (/\bid=/.test(tag) || /aria-label/.test(tag)) continue;
    // A control wrapped in its own <label> is labelled implicitly, which is allowed.
    const before = text.slice(0, match.index);
    const open = before.lastIndexOf('<label');
    const close = before.lastIndexOf('</label>');
    if (open > close) continue;
    problems.push(`${name}: a form control without id, aria-label or a wrapping label`);
  }

  for (const match of text.matchAll(/<a\b[^>]*href="#"[^>]*>/g)) {
    problems.push(`${name}: a link that goes nowhere`);
  }

  if (/<div[^>]*onClick/.test(text)) {
    problems.push(`${name}: a click handler on a non-interactive element`);
  }
}

for (const app of ['apps', 'packages']) {
  try {
    walk(join(ROOT, app));
  } catch {
    // Not every app exists in every branch.
  }
}

if (problems.length > 0) {
  console.error('Static accessibility problems (J §4):');
  for (const problem of problems) console.error(`  ${problem}`);
  process.exit(1);
}
console.log('Static accessibility: headings, labels, alt text and links are in order.');

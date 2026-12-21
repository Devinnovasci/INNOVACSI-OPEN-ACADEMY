#!/usr/bin/env node
/**
 * J §4, §14: only the seven colours and their tints appear in the product. This scans the
 * source for hex colours and fails on any value that is not a token.
 */
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join, extname } from 'node:path';

const ROOT = new URL('..', import.meta.url).pathname;
const TOKENS = JSON.parse(readFileSync(join(ROOT, 'packages/ui/brand.tokens.json'), 'utf8'));

const allowed = new Set();
for (const value of Object.values(TOKENS.colour)) allowed.add(value.toUpperCase());
for (const tint of Object.values(TOKENS.tint)) {
  for (const value of Object.values(tint)) allowed.add(value.toUpperCase());
}

const SKIP = new Set(['node_modules', '.next', 'dist', 'build', '.git', 'supabase']);
const EXT = new Set(['.ts', '.tsx', '.css', '.js', '.jsx', '.mjs', '.html']);
const FILES = ['apps', 'packages', 'scripts'];

const offences = [];
function walk(path) {
  for (const entry of readdirSync(path)) {
    if (SKIP.has(entry)) continue;
    const full = join(path, entry);
    if (statSync(full).isDirectory()) walk(full);
    else if (EXT.has(extname(full))) scan(full);
  }
}

function scan(file) {
  const text = readFileSync(file, 'utf8');
  const lines = text.split('\n');
  lines.forEach((line, index) => {
    const isTokenFile = file.endsWith('brand.tokens.json');
    if (isTokenFile) return;
    for (const match of line.matchAll(/#[0-9a-fA-F]{3,8}\b/g)) {
      const value = match[0].toUpperCase();
      if (!allowed.has(value)) offences.push(`${file.replace(ROOT, '')}:${index + 1} ${match[0]}`);
    }
  });
}

for (const dir of FILES) {
  try {
    walk(join(ROOT, dir));
  } catch {
    // A directory that does not exist yet is not an offence.
  }
}

if (offences.length > 0) {
  console.error('Colours outside the brand tokens (J §4):');
  for (const offence of offences) console.error(`  ${offence}`);
  process.exit(1);
}
console.log(`Colour tokens: ${allowed.size} permitted values, no others found.`);

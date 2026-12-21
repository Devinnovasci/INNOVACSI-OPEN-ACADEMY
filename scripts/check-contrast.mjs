#!/usr/bin/env node
/**
 * J §4 and §25: every pair in use passes WCAG 2.1 AA. The rules are the palette rules, so this
 * fails if a token is changed to something that breaks them.
 */
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

const ROOT = new URL('..', import.meta.url).pathname;
const { colour, contrast } = JSON.parse(readFileSync(join(ROOT, 'packages/ui/brand.tokens.json'), 'utf8'));

function luminance(hex) {
  const value = hex.replace('#', '');
  const [r, g, b] = [0, 2, 4].map((offset) => {
    const channel = parseInt(value.slice(offset, offset + 2), 16) / 255;
    return channel <= 0.03928 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

function ratio(a, b) {
  const [high, low] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (high + 0.05) / (low + 0.05);
}

const checks = [
  ['body text is Dark Navy on White', colour.darkNavy, colour.white, contrast.body],
  ['links are Deep Blue on White', colour.deepBlue, colour.white, contrast.body],
  ['purple text on white', colour.purple, colour.white, contrast.body],
  ['Electric Blue on White', colour.electricBlue, colour.white, contrast.body],
  ['white on Deep Blue', colour.white, colour.deepBlue, contrast.body],
  ['white on Purple', colour.white, colour.purple, contrast.body],
  ['white on Electric Blue', colour.white, colour.electricBlue, contrast.body],
  ['white on Dark Navy', colour.white, colour.darkNavy, contrast.body],
  ['InnovaSci Blue on White is large text only', colour.blue, colour.white, contrast.large],
  ['Cyan text only on Dark Navy', colour.cyan, colour.darkNavy, contrast.body],
];

let failed = 0;
for (const [label, foreground, background, minimum] of checks) {
  const value = ratio(foreground, background);
  const pass = value >= minimum;
  if (!pass) failed += 1;
  console.log(`${pass ? 'ok  ' : 'FAIL'} ${label}: ${value.toFixed(2)}:1 (needs ${minimum}:1)`);
}

if (failed > 0) {
  console.error(`${failed} contrast pair(s) below the AA minimum (J §4).`);
  process.exit(1);
}
console.log('Contrast: every pair in the palette passes.');

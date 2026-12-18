#!/usr/bin/env node
// SM-K guard: no secrets in the repository.
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join, extname } from 'node:path';

const skipDirs = new Set(['.git', 'node_modules', '.next', 'dist', 'build', 'coverage', '.turbo', '.vercel']);
const textExt = new Set(['.ts', '.tsx', '.js', '.jsx', '.mjs', '.cjs', '.json', '.toml', '.yml', '.yaml', '.sql', '.md', '.txt', '.env', '.example', '.sh', '.py']);
const allow = /(example|placeholder|your[-_]|change[-_]?me|<[^>]+>|xxx|\*\*\*|\.\.\.|test|sample|dummy|redacted)/i;

const patterns = [
  [/service_role[\s\S]{0,120}eyJ[A-Za-z0-9_-]{20,}/, 'service_role JWT'],
  [/eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/, 'JWT'],
  [/sk_live_[A-Za-z0-9]{10,}/, 'Stripe live key'],
  [/-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----/, 'private key'],
  [/ghp_[A-Za-z0-9]{20,}/, 'GitHub token'],
  [/github_pat_[A-Za-z0-9_]{20,}/, 'GitHub fine-grained token'],
  [/(?:POSTMARK_API_KEY|TERMII_API_KEY|SUPABASE_SECRET_KEY|SUPABASE_SERVICE_ROLE_KEY)\s*=\s*[^\s"'#]{8,}/, 'API key assignment'],
];

const files = [];
(function walk(d) {
  for (const name of readdirSync(d)) {
    if (skipDirs.has(name)) continue;
    const p = join(d, name);
    const st = statSync(p);
    if (st.isDirectory()) walk(p);
    else if (textExt.has(extname(p)) || name.startsWith('.env')) files.push(p);
  }
})('.');

const hits = [];
for (const f of files) {
  const lines = readFileSync(f, 'utf8').split('\n');
  lines.forEach((line, i) => {
    for (const [re, label] of patterns) {
      if (re.test(line) && !allow.test(line)) hits.push(`${f}:${i + 1}: possible ${label}`);
    }
  });
}

if (hits.length) {
  console.error('SM-K secret scan failed:');
  for (const h of hits) console.error(' - ' + h);
  process.exit(1);
}
console.log(`SM-K secret scan passed (${files.length} files).`);

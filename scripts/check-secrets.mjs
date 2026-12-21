#!/usr/bin/env node
// K §9: no secret in the repository, checked on every build. A value that is obviously a
// placeholder is allowed so the runbooks and the CI stubs stay readable.
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";

const PATTERNS = [
  { name: "private key", re: /-----BEGIN [A-Z ]*PRIVATE KEY-----/ },
  { name: "AWS access key", re: /\bAKIA[0-9A-Z]{16}\b/ },
  { name: "GitHub token", re: /\bgh[pousr]_[A-Za-z0-9]{20,}/ },
  { name: "Slack token", re: /\bxox[baprs]-[A-Za-z0-9-]{10,}/ },
  { name: "Stripe live key", re: /\bsk_live_[A-Za-z0-9]{10,}/ },
  { name: "JSON web token", re: /\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/ },
  { name: "service role key assignment", re: /SERVICE_ROLE_KEY\s*[:=]\s*['"][^'"]{20,}['"]/ },
];

const PLACEHOLDER = /(placeholder|example|dummy|fake|sample|redacted|changeme|your[-_ ]|<[^>]+>|\.\.\.|xxx|test-key|ci-)/i;

const files = execFileSync("git", ["ls-files", "-z"], { encoding: "utf8" })
  .split("\0")
  .filter(Boolean)
  .filter((f) => !/(^|\/)(node_modules|\.next|dist|coverage)\//.test(f))
  .filter((f) => /\.(ts|tsx|js|mjs|json|sql|toml|ya?ml|md|env|sh|txt)$|(^|\/)\.env/.test(f));

const findings = [];

for (const file of files) {
  let text;
  try {
    text = readFileSync(file, "utf8");
  } catch {
    continue;
  }
  const lines = text.split("\n");
  lines.forEach((line, index) => {
    if (PLACEHOLDER.test(line)) return;
    for (const { name, re } of PATTERNS) {
      if (re.test(line)) findings.push(`${file}:${index + 1}  ${name}`);
    }
  });
}

if (findings.length > 0) {
  console.error("Secrets found in the repository (K §9):");
  for (const finding of findings) console.error(`  ${finding}`);
  process.exit(1);
}

console.log(`Secret scan: ${files.length} files, no secret found.`);

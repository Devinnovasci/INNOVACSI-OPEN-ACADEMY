#!/usr/bin/env node
// K §15: a destructive migration needs an approved note in the same file. The note names who
// approved it, so a reviewer can check the approval rather than trust the diff.
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";

const DESTRUCTIVE = /^\s*(drop\s+(table|column|schema|type)|truncate\s|alter\s+table\s+\S+\s+drop\s+column)/im;
const APPROVAL = /--\s*destructive:\s*approved by\s+\S+/i;

const base = process.env.BASE_REF || "origin/main";

function changedMigrations() {
  try {
    const out = execFileSync(
      "git",
      ["diff", "--name-only", "--diff-filter=AM", `${base}...HEAD`, "--", "supabase/migrations"],
      { encoding: "utf8" },
    );
    const list = out.split("\n").filter(Boolean);
    if (list.length > 0) return list;
  } catch {
    // No base to compare against, so check every migration.
  }
  return execFileSync("git", ["ls-files", "supabase/migrations"], { encoding: "utf8" })
    .split("\n")
    .filter(Boolean);
}

const problems = [];

for (const file of changedMigrations()) {
  let text;
  try {
    text = readFileSync(file, "utf8");
  } catch {
    continue;
  }
  if (DESTRUCTIVE.test(text) && !APPROVAL.test(text)) {
    problems.push(file);
  }
}

if (problems.length > 0) {
  console.error("Destructive migrations without an approved note (K §15):");
  for (const file of problems) console.error(`  ${file}`);
  console.error('Add a line such as: -- destructive: approved by <name>, <date>, <reason>');
  process.exit(1);
}

console.log("Migration guard: no unapproved destructive change.");

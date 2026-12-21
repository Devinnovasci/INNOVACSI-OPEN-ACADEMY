#!/usr/bin/env node
// K §15: a release is refused inside an exam window or in the 24 hours before a run starts.
// The deploy workflow calls this with SUPABASE_DB_URL set; without a database it does nothing.
import { execFileSync } from "node:child_process";

const url = process.env.SUPABASE_DB_URL;

if (!url) {
  console.log("Release window: no SUPABASE_DB_URL, nothing to check.");
  process.exit(0);
}

const reason = execFileSync("psql", [url, "-Atc", "select coalesce(ops.release_freeze_reason(), '')"], {
  encoding: "utf8",
}).trim();

if (reason) {
  console.error(`Release refused: ${reason} (K §15).`);
  process.exit(1);
}

console.log("Release window: no freeze in force.");

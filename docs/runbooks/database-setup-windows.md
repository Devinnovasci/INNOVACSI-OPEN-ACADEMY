# Database setup on Windows, from Anaconda Prompt

Builds a Supabase database from this repository: 89 migrations in order, then 29 seed files.
Every file can be applied more than once, so the same command works the first time and every
time after.

Use it for a fresh project, a broken one, or a project that drifted because files were pasted
into the SQL Editor by hand.

## 1. Install `psql`

Anaconda Prompt does not ship with Postgres. This adds the client, which is all we need:

```
conda install -c conda-forge postgresql
psql --version
```

Close and reopen Anaconda Prompt after the install if `psql` is not recognised.

## 2. Get the connection string

Supabase dashboard, then Project settings, then Database, then Connection string, then URI.

Take the port 5432 string. That is the direct connection, or the session pooler if the project
is on IPv4-only networking. Do not use the 6543 transaction pooler: it cannot run DDL reliably.

Add `?sslmode=require` to the end.

If the password contains `@`, `:`, `/`, `?`, `#` or `&`, percent-encode it. `p@ss` becomes
`p%40ss`. This is the single most common cause of `password authentication failed`.

## 3. Point the terminal at the database

```
cd C:\path\to\INNOVACSI-OPEN-ACADEMY
set DATABASE_URL=postgresql://postgres:PASSWORD@db.xxxx.supabase.co:5432/postgres?sslmode=require
psql "%DATABASE_URL%" -c "select current_database();"
```

`set` lasts for the current window only. In PowerShell the equivalent is
`$env:DATABASE_URL="postgresql://..."`.

## 4. Build or rebuild

```
powershell -ExecutionPolicy Bypass -File scripts\db-setup.ps1 -Reset
```

That drops the project's own schemas, applies every migration in filename order, applies every
seed, and finishes by running the verifier.

Without `-Reset` it only adds what is missing. That is the mode to use when a new migration
lands: nothing existing is touched, nothing is duplicated.

Flags:

| flag | effect |
| --- | --- |
| `-Reset` | drop `api`, `ops`, `platform`, `engage`, `credentials`, `finance`, `assessment`, `learning`, `admissions`, `catalogue`, `audit`, `core` first. Destroys data. |
| `-SkipSeeds` | migrations only |
| `-NoVerify` | skip the final check |
| `-DatabaseUrl <url>` | pass the string directly instead of using the environment variable |

## 5. Read the output

Each file prints one line, `[12/89] 20261220120100_catalogue_structure.sql`. The script stops at
the first failure and names the file, so a red error always points at one migration.

`NOTICE: relation "gates" already exists, skipping` is expected on a second run. It means the
guard did its job.

The last block is the verifier. Every row should read `ok`. `MISSING` under `1 history` alone is
normal when the Supabase CLI has never pushed to this project; sections `2 objects` and `3 seeds`
are the ones that matter.

## 6. Check from the SQL Editor instead

If you would rather not use the terminal, paste `supabase/checks/verify_migrations.sql` into the
SQL Editor. It is read-only and reports the same three things: which migrations are recorded,
whether the objects exist, and whether the seed rows are there.

## 7. What "rerunnable" means here

Every statement that creates something now checks first.

| statement | guard |
| --- | --- |
| `create schema` | `if not exists` |
| `create table`, `create index`, `create sequence`, `create extension` | `if not exists` |
| `create type` | wrapped in a `do` block that swallows `duplicate_object` |
| `create policy` | `drop policy if exists` immediately before |
| `create trigger` | `drop trigger if exists` immediately before |
| `create view` | `create or replace view` |
| `create function` | already `create or replace function` |
| reference-data `insert` | `on conflict do nothing` |
| seed files | `on conflict do nothing`, or a `where not exists` guard |

Two consequences worth knowing. Re-running a migration will not bring a dropped table back into
an empty state — `create table if not exists` skips, it does not repair. And `on conflict do
nothing` never overwrites a row you edited by hand, so a seed change needs the old row removed
first, or a full `-Reset`.

## 8. Troubleshooting

| symptom | cause | fix |
| --- | --- | --- |
| `FATAL: password authentication failed` | password not URL-encoded, or the project password was reset | percent-encode it, or copy the string again from the dashboard |
| `FATAL: no pg_hba.conf entry` | wrong host, or the direct connection is IPv6-only | use the session pooler string on port 5432 |
| `'psql' is not recognized` | client not installed, or PATH not refreshed | `conda install -c conda-forge postgresql`, then reopen the prompt |
| `psql: error: could not translate host name` | typo in the project reference | copy the host again, it looks like `db.abcdefghijkl.supabase.co` |
| `server does not support SSL` | `?sslmode=require` missing or wrong | add `?sslmode=require` |
| script refuses to run | PowerShell execution policy | keep the `powershell -ExecutionPolicy Bypass -File` prefix |
| `permission denied for schema auth` | connected as a non-owner role | connect as `postgres` |
| garbled text in errors | console encoding | `set PGCLIENTENCODING=UTF8` |
| `cannot drop schema ... because other objects depend on it` | running `drop_schemas.sql` by hand out of order | it uses `cascade`; run the file, not single statements |

## 9. Local database instead of a hosted one

If Docker Desktop is installed, the Supabase CLI does the same job without a connection string:

```
npx supabase start
npx supabase db reset
```

`db reset` applies migrations and seeds in one step. It reads the seed list from
`supabase/config.toml`, so a new seed file must be added there as well as to `supabase/seed`.

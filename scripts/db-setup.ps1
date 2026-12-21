# Applies every migration and seed to a Postgres database, in order, and can be run as
# often as you like: the migrations and seeds skip what is already there.
#
#   powershell -ExecutionPolicy Bypass -File scripts\db-setup.ps1 -Reset
#
# -Reset drops the project's own schemas first, which is the only way to get a known state.
[CmdletBinding()]
param(
  [string]$DatabaseUrl = $env:DATABASE_URL,
  [switch]$Reset,
  [switch]$SkipSeeds,
  [switch]$NoVerify
)

$ErrorActionPreference = 'Stop'

if (-not $DatabaseUrl) {
  throw 'Set DATABASE_URL first, or pass -DatabaseUrl. Example: set DATABASE_URL=postgresql://postgres:PASSWORD@db.xxxx.supabase.co:5432/postgres?sslmode=require'
}

$psql = Get-Command psql -ErrorAction SilentlyContinue
if (-not $psql) {
  throw 'psql was not found. In Anaconda Prompt run: conda install -c conda-forge postgresql'
}

$root = Split-Path -Parent $PSScriptRoot
$migrations = Join-Path $root 'supabase\migrations'
$seed = Join-Path $root 'supabase\seed'
$checks = Join-Path $root 'supabase\checks'

function Invoke-Sql {
  param([string]$Path, [string]$Label)
  if (-not (Test-Path $Path)) { throw "Missing file: $Path" }
  if ($Label) { Write-Host $Label -ForegroundColor DarkGray }
  & psql $DatabaseUrl --quiet --no-psqlrc -v ON_ERROR_STOP=1 -f $Path
  if ($LASTEXITCODE -ne 0) { throw "psql failed on $Path (exit $LASTEXITCODE)" }
}

function Get-SqlFiles {
  param([string]$Directory)
  Get-ChildItem -Path $Directory -Filter *.sql | Sort-Object Name
}

Write-Host "Database: $($DatabaseUrl -replace ':[^:@/]+@', ':***@')" -ForegroundColor Cyan

if ($Reset) {
  Invoke-Sql -Path (Join-Path $checks 'drop_schemas.sql') -Label 'Dropping the project schemas'
}

$files = Get-SqlFiles -Directory $migrations
$index = 0
foreach ($file in $files) {
  $index++
  Invoke-Sql -Path $file.FullName -Label "[$index/$($files.Count)] $($file.Name)"
}
Write-Host "Migrations applied: $index" -ForegroundColor Green

if (-not $SkipSeeds) {
  $seedFiles = Get-SqlFiles -Directory $seed
  $seedIndex = 0
  foreach ($file in $seedFiles) {
    $seedIndex++
    Invoke-Sql -Path $file.FullName -Label "seed [$seedIndex/$($seedFiles.Count)] $($file.Name)"
  }
  Write-Host "Seeds applied: $seedIndex" -ForegroundColor Green
}

if (-not $NoVerify) {
  Invoke-Sql -Path (Join-Path $checks 'verify_migrations.sql') -Label 'Verifying'
}

Write-Host 'Done. Every row above should read ok.' -ForegroundColor Green

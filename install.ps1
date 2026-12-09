<#
.SYNOPSIS
  Installs the skills in .\skills into the personal Claude Code skills directory (~/.claude/skills).

.DESCRIPTION
  Non-destructive:
    - Skills not yet installed are copied.
    - Installed skills identical to the source are skipped.
    - Installed skills that differ are backed up to ~/.claude/skill-backups/<timestamp>/ before being replaced.
  Skills in the target directory that are not part of this library are never touched.

.PARAMETER DryRun
  Show what would happen without changing anything.

.PARAMETER Skill
  Install only the named skill(s), e.g. -Skill laravel,mysql

.PARAMETER Project
  Install into <Project>\.claude\skills (project-scoped, committed with that project)
  instead of the personal ~/.claude/skills directory.

.EXAMPLE
  .\install.ps1 -DryRun
  .\install.ps1
  .\install.ps1 -Skill laravel
  .\install.ps1 -Project C:\laragon\www\my-app -Skill software-engineering,laravel,mysql,tdd-testing
#>
[CmdletBinding()]
param(
    [switch]$DryRun,
    [string[]]$Skill,
    [string]$Project
)

$ErrorActionPreference = 'Stop'

$source = Join-Path $PSScriptRoot 'skills'
$claudeHome = Join-Path $env:USERPROFILE '.claude'
if ($Project) {
    if (-not (Test-Path $Project -PathType Container)) { throw "Project directory not found: $Project" }
    $target = Join-Path (Resolve-Path $Project) '.claude\skills'
} else {
    $target = Join-Path $claudeHome 'skills'
}
# Backups always go to the user profile, never into a project (so they are never committed)
$backupRoot = Join-Path $claudeHome ('skill-backups\' + (Get-Date -Format 'yyyyMMdd-HHmmss'))

function Get-TreeHash([string]$Path) {
    Get-ChildItem -Path $Path -Recurse -File |
        Sort-Object FullName |
        ForEach-Object {
            $relative = $_.FullName.Substring($Path.Length).TrimStart('\', '/')
            "$relative|$((Get-FileHash -Path $_.FullName -Algorithm SHA256).Hash)"
        } | Out-String
}

if (-not (Test-Path $source)) { throw "Source directory not found: $source" }
if (-not $DryRun) { New-Item -ItemType Directory -Force -Path $target | Out-Null }

$skills = Get-ChildItem -Path $source -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'SKILL.md') }
if ($Skill) { $skills = $skills | Where-Object { $Skill -contains $_.Name } }

$summary = @{ Installed = 0; Updated = 0; Unchanged = 0 }

foreach ($s in $skills) {
    $dest = Join-Path $target $s.Name

    if (-not (Test-Path $dest)) {
        Write-Host "[install]   $($s.Name)" -ForegroundColor Green
        if (-not $DryRun) { Copy-Item -Path $s.FullName -Destination $dest -Recurse }
        $summary.Installed++
        continue
    }

    if ((Get-TreeHash $s.FullName) -eq (Get-TreeHash $dest)) {
        Write-Host "[unchanged] $($s.Name)" -ForegroundColor DarkGray
        $summary.Unchanged++
        continue
    }

    $backup = Join-Path $backupRoot $s.Name
    Write-Host "[update]    $($s.Name)  (backup -> $backup)" -ForegroundColor Yellow
    if (-not $DryRun) {
        New-Item -ItemType Directory -Force -Path $backupRoot | Out-Null
        Move-Item -Path $dest -Destination $backup
        Copy-Item -Path $s.FullName -Destination $dest -Recurse
    }
    $summary.Updated++
}

$mode = if ($DryRun) { ' (dry run, nothing changed)' } else { '' }
Write-Host ""
Write-Host "Done$mode. Installed: $($summary.Installed)  Updated: $($summary.Updated)  Unchanged: $($summary.Unchanged)"
Write-Host "Target: $target"
if ($summary.Updated -gt 0 -and -not $DryRun) { Write-Host "Backups: $backupRoot" }
Write-Host "Restart Claude Code (or start a new session) to load new skills."

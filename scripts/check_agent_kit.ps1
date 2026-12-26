# check_agent_kit.ps1 — Lightweight consistency checker for sikayet_uygulamasi agent docs.
# Checks: size caps, SKILLS.md <-> .agents/skills sync, and backticked relative doc/script paths.
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Stop'
$problems = [System.Collections.Generic.List[string]]::new()
$checks = 0

function Check-Size($path, $capBytes) {
    $script:checks++
    if (-not (Test-Path $path)) {
        $script:problems.Add("missing: $path")
        return
    }
    $len = (Get-Item $path).Length
    if ($len -gt $capBytes) {
        $script:problems.Add("size cap exceeded: $path ($len B > $capBytes B)")
    }
}

Check-Size (Join-Path $Root 'AGENTS.md') 10000
Check-Size (Join-Path $Root 'CLAUDE.md') 500
Check-Size (Join-Path $Root 'GEMINI.md') 500
Check-Size (Join-Path $Root 'ROADMAP.md') 12000
Check-Size (Join-Path $Root 'SKILLS.md') 6000
Check-Size (Join-Path $Root 'docs\DECISIONS.md') 20000

$skillDirs = Get-ChildItem -Path (Join-Path $Root '.agents\skills') -Directory -ErrorAction SilentlyContinue
$skillsIndex = if (Test-Path (Join-Path $Root 'SKILLS.md')) { Get-Content -Raw (Join-Path $Root 'SKILLS.md') } else { '' }

$actualSkills = @()
foreach ($dir in $skillDirs) {
    $skillFile = Join-Path $dir.FullName 'SKILL.md'
    Check-Size $skillFile 10000
    $actualSkills += $dir.Name
    $checks++
    if ($skillsIndex -notmatch [regex]::Escape($dir.Name)) {
        $problems.Add("skill '$($dir.Name)' exists under .agents/skills/ but is not listed in SKILLS.md")
    }
}

$listedMatches = [regex]::Matches($skillsIndex, '\.agents/skills/([a-z0-9-]+)/SKILL\.md')
foreach ($m in $listedMatches) {
    $name = $m.Groups[1].Value
    $checks++
    if ($actualSkills -notcontains $name) {
        $problems.Add("SKILLS.md lists '$name' but .agents/skills/$name/SKILL.md is missing")
    }
}

# Check backticked existing doc/script paths inside AGENTS.md and SKILLS.md
$plannedPrefixes = @('lib/', 'assets/', 'test/', '../')
foreach ($docName in @('AGENTS.md', 'SKILLS.md')) {
    $docPath = Join-Path $Root $docName
    $raw = Get-Content -Raw $docPath
    $pathMatches = [regex]::Matches($raw, '`((?:docs|scripts|\.agents)/[A-Za-z0-9_./-]+)`')
    foreach ($m in $pathMatches) {
        $rel = $m.Groups[1].Value
        if ($rel -match '\*' -or $rel -match '<') { continue }
        $checks++
        $full = Join-Path $Root ($rel -replace '/', '\')
        if (-not (Test-Path $full)) {
            $problems.Add("$docName references missing path: $rel")
        }
    }
}

if ($problems.Count -eq 0) {
    Write-Host "check_agent_kit: OK ($checks checks)"
    exit 0
} else {
    foreach ($p in $problems) { Write-Host "check_agent_kit: PROBLEM - $p" }
    Write-Host "check_agent_kit: $($problems.Count) problem(s) in $checks checks"
    exit 1
}

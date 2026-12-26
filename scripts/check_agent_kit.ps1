# check_agent_kit.ps1 - Consistency checker for sikayet_uygulamasi docs and skills.
# Checks: size caps, SKILLS.md <-> .agents/skills sync, dead paths and links, class
# names that no longer exist, portal enum lists, template count, legislation line ranges.
# Runs on Windows and Linux (CI).
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Stop'
$problems = [System.Collections.Generic.List[string]]::new()
$checks = 0

function Read-Text($rel) {
    return Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $Root $rel)
}

function Check-Size($rel, $capBytes) {
    $script:checks++
    $path = Join-Path $Root $rel
    if (-not (Test-Path -LiteralPath $path)) {
        $script:problems.Add("missing: $rel")
        return
    }
    # Line endings differ per machine, so measure with LF.
    $len = [Text.Encoding]::UTF8.GetByteCount(((Read-Text $rel) -replace "`r`n", "`n"))
    if ($len -gt $capBytes) {
        $script:problems.Add("size cap exceeded: $rel ($len B > $capBytes B)")
    }
}

Check-Size 'AGENTS.md' 10000
Check-Size 'CLAUDE.md' 500
Check-Size 'GEMINI.md' 500
Check-Size 'ROADMAP.md' 12000
Check-Size 'SKILLS.md' 6000
Check-Size 'docs/DECISIONS.md' 20000
Check-Size 'docs/ACIK_SORUNLAR.md' 16000

# --- Skills <-> SKILLS.md ---
$skillsIndex = Read-Text 'SKILLS.md'
$actualSkills = @(Get-ChildItem -LiteralPath (Join-Path $Root '.agents/skills') -Directory -Force | ForEach-Object Name)
foreach ($name in $actualSkills) {
    Check-Size ".agents/skills/$name/SKILL.md" 10000
    $checks++
    if ($skillsIndex -notmatch [regex]::Escape($name)) {
        $problems.Add("skill '$name' exists under .agents/skills/ but is not listed in SKILLS.md")
    }
}
foreach ($m in [regex]::Matches($skillsIndex, '\.agents/skills/([a-z0-9-]+)/SKILL\.md')) {
    $checks++
    if ($actualSkills -notcontains $m.Groups[1].Value) {
        $problems.Add("SKILLS.md lists '$($m.Groups[1].Value)' but its SKILL.md is missing")
    }
}

# --- Dead paths, dead links, unknown class names ---
# DECISIONS.md is a historical log, so it is only checked for links.
$docs = @('AGENTS.md', 'README.md', 'ROADMAP.md', 'SKILLS.md', 'docs/PROJECT_PLAN.md',
    'docs/PORTAL_ADAPTERS.md', 'docs/ACIK_SORUNLAR.md', 'docs/DECISIONS.md', 'docs/mevzuat/README.md')
$docs += $actualSkills | ForEach-Object { ".agents/skills/$_/SKILL.md" }

# Names that docs may mention before the code exists. Remove once implemented.
$plannedNames = @('AiHandoffEnhancer', 'LocalModelTemplateMatcher')
# Ordinary words that only look like class names.
$plannedNames += 'ProGuard'
$libText = (Get-ChildItem -LiteralPath (Join-Path $Root 'lib') -Recurse -Filter '*.dart' |
    ForEach-Object { Get-Content -Raw -Encoding UTF8 -LiteralPath $_.FullName }) -join "`n"
$codeNames = [System.Collections.Generic.HashSet[string]]::new()
foreach ($m in [regex]::Matches($libText, '\b(?:class|enum|mixin|extension)\s+([A-Z]\w+)')) {
    [void]$codeNames.Add($m.Groups[1].Value)
}
$nameSuffix = 'Service|Repository|Adapter|Registry|Engine|Matcher|Formatter|Guard|Validator|Validators|Enhancer|Screen|Capabilities|Controller'

foreach ($doc in $docs) {
    if (-not (Test-Path -LiteralPath (Join-Path $Root $doc))) {
        $problems.Add("missing: $doc")
        continue
    }
    $raw = Read-Text $doc
    $docDir = Split-Path -Parent (Join-Path $Root $doc)

    foreach ($m in [regex]::Matches($raw, '\]\((?!https?:|#|mailto:)([^)\s]+)\)')) {
        $checks++
        $target = $m.Groups[1].Value -replace '#.*$', ''
        if (-not (Test-Path -LiteralPath (Join-Path $docDir $target))) {
            $problems.Add("$doc has a broken link: $target")
        }
    }
    if ($doc -eq 'docs/DECISIONS.md') { continue }

    foreach ($m in [regex]::Matches($raw, '`((?:docs|scripts|lib|assets|test|android|ios|web|\.agents)/[^`\s]+)`')) {
        $rel = $m.Groups[1].Value -replace '#.*$', '' -replace ':\d.*$', ''
        if ($rel -match '[*<>{}]') { continue }
        $checks++
        if (-not (Test-Path -LiteralPath (Join-Path $Root $rel))) {
            $problems.Add("$doc references missing path: $rel")
        }
    }
    foreach ($m in [regex]::Matches($raw, "\b([A-Z][A-Za-z0-9]*(?:$nameSuffix))\b")) {
        $name = $m.Groups[1].Value
        if ($name -match "^(?:$nameSuffix)$" -or $plannedNames -contains $name) { continue }
        $checks++
        if (-not $codeNames.Contains($name)) {
            $problems.Add("$doc mentions '$name', which does not exist in lib/")
        }
    }
}

# --- Portal enums: doc list must equal code ---
$enumPattern = 'enum\s+(Portal\w+)\s*\{([^}]*)\}'
function Get-Enums($text) {
    $map = @{}
    foreach ($m in [regex]::Matches($text, $enumPattern)) {
        $map[$m.Groups[1].Value] = (@($m.Groups[2].Value -split ',' | ForEach-Object Trim | Where-Object { $_ }) -join ', ')
    }
    return $map
}
$codeEnums = Get-Enums (Read-Text 'lib/portals/portal_adapter.dart')
$docEnums = Get-Enums (Read-Text 'docs/PORTAL_ADAPTERS.md')
foreach ($name in $codeEnums.Keys) {
    $checks++
    if ($docEnums[$name] -ne $codeEnums[$name]) {
        $problems.Add("docs/PORTAL_ADAPTERS.md enum $name is '$($docEnums[$name])' but code has '$($codeEnums[$name])'")
    }
}

# --- Template count stated in README and ROADMAP ---
$templates = Read-Text 'assets/templates/pedestrian_templates.json' | ConvertFrom-Json
foreach ($doc in @('README.md', 'ROADMAP.md')) {
    $checks++
    $m = [regex]::Match((Read-Text $doc), '(?i)(\d+) yaya .ncelikli')
    if (-not $m.Success) {
        $problems.Add("$doc no longer states the template count")
    } elseif ([int]$m.Groups[1].Value -ne @($templates).Count) {
        $problems.Add("$doc says $($m.Groups[1].Value) templates but the JSON has $(@($templates).Count)")
    }
}

# --- Legislation index: files exist and line ranges are inside the file ---
$lineCounts = @{}
foreach ($m in [regex]::Matches((Read-Text 'docs/mevzuat/KONU_MADDE_INDEKSI.md'), '`((?:kanunlar|yonetmelikler|ekler|kilavuzlar)/[^`#]+)#L(\d+)-L(\d+)`')) {
    $checks++
    $rel = $m.Groups[1].Value
    if (-not $lineCounts.ContainsKey($rel)) {
        $full = Join-Path $Root "docs/mevzuat/$rel"
        $lineCounts[$rel] = if (Test-Path -LiteralPath $full) { [IO.File]::ReadAllLines($full).Count } else { 0 }
    }
    if ([int]$m.Groups[3].Value -gt $lineCounts[$rel] -or [int]$m.Groups[2].Value -gt [int]$m.Groups[3].Value) {
        $problems.Add("KONU_MADDE_INDEKSI.md range is outside the file: $($m.Value)")
    }
}

if ($problems.Count -eq 0) {
    Write-Host "check_agent_kit: OK ($checks checks)"
    exit 0
}
foreach ($p in $problems) { Write-Host "check_agent_kit: PROBLEM - $p" }
Write-Host "check_agent_kit: $($problems.Count) problem(s) in $checks checks"
exit 1

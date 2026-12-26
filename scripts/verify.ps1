# verify.ps1 - The single gate to run before every commit (also used by CI).
# Runs analysis, Flutter tests, JS adapter tests and the doc checker at the same time
# and prints the output of any step that failed. Requires PowerShell 7 (pwsh).
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $Root

flutter pub get --enforce-lockfile
if ($LASTEXITCODE -ne 0) { Write-Host 'verify: FAILED (pub get)'; exit 1 }

$steps = [ordered]@{
    'flutter analyze' = { flutter analyze --no-pub }
    'flutter test'    = { flutter test --no-pub --reporter expanded }
    'JS adapters'     = { node --test test/adapters/js_adapters_test.mjs }
    'docs and skills' = { pwsh -NoProfile -File scripts/check_agent_kit.ps1 }
}

$jobs = foreach ($name in $steps.Keys) {
    Start-ThreadJob -Name $name -ArgumentList $Root, $steps[$name].ToString() -ScriptBlock {
        param($dir, $command)
        Set-Location -LiteralPath $dir
        $output = & ([scriptblock]::Create($command)) 2>&1 | Out-String
        [pscustomobject]@{ Code = $LASTEXITCODE; Output = $output }
    }
}

$failed = 0
foreach ($job in $jobs) {
    $result = $job | Receive-Job -Wait -ErrorAction Continue
    if ($null -ne $result -and $result.Code -eq 0) {
        Write-Host "PASS  $($job.Name)"
    } else {
        $failed++
        Write-Host "FAIL  $($job.Name)"
        if ($null -ne $result) { Write-Host $result.Output }
    }
}
$jobs | Remove-Job -Force

if ($failed -gt 0) { Write-Host "verify: FAILED ($failed step(s))"; exit 1 }
Write-Host 'verify: OK'
exit 0

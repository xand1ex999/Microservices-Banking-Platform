# Usage (from any directory):
#   .\load-tests\k6\run.ps1              -> runs smoke.js
#   .\load-tests\k6\run.ps1 load.js      -> runs another script from this folder
#
# Reads LOADTEST_EMAIL, LOADTEST_PASSWORD and TOKEN from the repository-root .env
# (k6 itself does not read .env files). Uses a locally installed k6 if there is
# one; otherwise runs the official grafana/k6 Docker image inside the Compose
# network, where the gateway is reachable as http://api-gateway:8000.
param(
    [string]$Script = 'smoke.js'
)

$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$envFile = Join-Path $repoRoot '.env'
$varNames = @('LOADTEST_EMAIL', 'LOADTEST_PASSWORD', 'TOKEN')

function Get-DotEnvValue([string]$Name) {
    if (-not (Test-Path -LiteralPath $envFile)) { return $null }
    $line = Get-Content -LiteralPath $envFile |
        Where-Object { $_ -match "^\s*$Name\s*=" } |
        Select-Object -Last 1
    if (-not $line) { return $null }
    $value = ($line -replace "^\s*$Name\s*=\s*", '').Trim()
    if ($value.Length -ge 2 -and
        (($value.StartsWith('"') -and $value.EndsWith('"')) -or
         ($value.StartsWith("'") -and $value.EndsWith("'")))) {
        $value = $value.Substring(1, $value.Length - 2)
    }
    return $value
}

foreach ($name in $varNames) {
    if (-not [Environment]::GetEnvironmentVariable($name)) {
        $value = Get-DotEnvValue $name
        if ($value) { [Environment]::SetEnvironmentVariable($name, $value) }
    }
}

if (-not $env:TOKEN -and -not ($env:LOADTEST_EMAIL -and $env:LOADTEST_PASSWORD)) {
    throw "Add LOADTEST_EMAIL and LOADTEST_PASSWORD (or TOKEN) to $envFile."
}

$scriptPath = Join-Path $PSScriptRoot $Script
if (-not (Test-Path -LiteralPath $scriptPath)) {
    throw "Script not found: $scriptPath"
}

if (Get-Command k6 -ErrorAction SilentlyContinue) {
    k6 run $scriptPath
} else {
    Write-Host 'k6 is not installed locally; using the grafana/k6 Docker image.'
    $envArgs = $varNames | ForEach-Object { '-e'; $_ }
    docker run --rm -i --network deployed_default `
        @envArgs -e BASE_URL=http://api-gateway:8000 `
        -v "${PSScriptRoot}:/scripts:ro" `
        grafana/k6 run "/scripts/$Script"
}

if ($LASTEXITCODE -ne 0) {
    throw "k6 reported a failed test (exit code $LASTEXITCODE). Review the summary above."
}

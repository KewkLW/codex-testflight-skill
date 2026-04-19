Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$sourceDir = Join-Path $repoRoot "skills\testflight"
$codexHome = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME ".codex" }
$destDir = Join-Path $codexHome "skills\testflight"

if (-not (Test-Path -LiteralPath $sourceDir)) {
    throw "Skill source not found: $sourceDir"
}

if (Test-Path -LiteralPath $destDir) {
    throw "Destination already exists: $destDir"
}

New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destDir) | Out-Null
Copy-Item -LiteralPath $sourceDir -Destination $destDir -Recurse

Write-Host "Installed to $destDir"
Write-Host "Restart Codex to pick up new skills."

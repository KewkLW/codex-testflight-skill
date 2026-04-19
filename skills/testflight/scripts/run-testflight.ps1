param(
    [Parameter(Mandatory = $true)]
    [string]$EnvFile,
    [string]$BuildNumber,
    [switch]$Sync,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Expand-LocalPath {
    param([string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $Value
    }

    if ($Value -eq "~") {
        return $HOME
    }

    if ($Value.StartsWith("~/") -or $Value.StartsWith("~\")) {
        return Join-Path $HOME $Value.Substring(2)
    }

    return [Environment]::ExpandEnvironmentVariables($Value)
}

function Get-EnvMap {
    param([string]$Path)

    $result = @{}
    foreach ($line in Get-Content -LiteralPath $Path) {
        $trimmed = $line.Trim()
        if (-not $trimmed -or $trimmed.StartsWith("#")) {
            continue
        }

        if ($trimmed -notmatch '^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$') {
            continue
        }

        $name = $matches[1]
        $value = $matches[2].Trim()

        if ($value.Length -ge 2) {
            if (($value.StartsWith('"') -and $value.EndsWith('"')) -or ($value.StartsWith("'") -and $value.EndsWith("'"))) {
                $value = $value.Substring(1, $value.Length - 2)
            }
        }

        $result[$name] = $value
    }

    return $result
}

function Quote-Bash {
    param([string]$Value)

    if ($null -eq $Value) {
        return "''"
    }

    return "'" + $Value.Replace("'", "'\''") + "'"
}

function Invoke-Logged {
    param(
        [string]$Summary,
        [scriptblock]$Action
    )

    if ($DryRun) {
        Write-Host "+ $Summary"
        return
    }

    & $Action
}

if (-not (Test-Path -LiteralPath $EnvFile)) {
    throw "Env file not found: $EnvFile"
}

$config = Get-EnvMap -Path $EnvFile
$macHost = if ($config.ContainsKey("TF_MAC_HOST") -and $config["TF_MAC_HOST"]) { $config["TF_MAC_HOST"] } else { "local" }
$projectDir = if ($config.ContainsKey("TF_PROJECT_DIR")) { $config["TF_PROJECT_DIR"] } else { "" }
$deployScript = if ($config.ContainsKey("TF_DEPLOY_SCRIPT") -and $config["TF_DEPLOY_SCRIPT"]) { $config["TF_DEPLOY_SCRIPT"] } else { "deploy-testflight.sh" }

if (-not $projectDir) {
    throw "TF_PROJECT_DIR is required"
}

if ($Sync -and ((-not $config.ContainsKey("TF_SYNC_SOURCE")) -or (-not $config.ContainsKey("TF_SYNC_DEST")) -or (-not $config["TF_SYNC_SOURCE"]) -or (-not $config["TF_SYNC_DEST"]))) {
    throw "TF_SYNC_SOURCE and TF_SYNC_DEST are required in sync mode"
}

if ($macHost -eq "local") {
    $localProjectDir = Expand-LocalPath $projectDir

    if ($Sync) {
        $syncSource = Expand-LocalPath $config["TF_SYNC_SOURCE"]
        $syncDest = Expand-LocalPath $config["TF_SYNC_DEST"]
        Invoke-Logged -Summary "sync local files from $syncSource to $syncDest" -Action {
            New-Item -ItemType Directory -Force -Path $syncDest | Out-Null
            if ($config.ContainsKey("TF_SYNC_FILES") -and $config["TF_SYNC_FILES"]) {
                foreach ($item in ($config["TF_SYNC_FILES"] -split '\s+')) {
                    $src = Join-Path $syncSource $item
                    $dst = Join-Path $syncDest $item
                    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
                    Copy-Item -LiteralPath $src -Destination $dst -Recurse -Force
                }
            } else {
                Get-ChildItem -LiteralPath $syncSource -Force | ForEach-Object {
                    Copy-Item -LiteralPath $_.FullName -Destination $syncDest -Recurse -Force
                }
            }
        }
    }

    Invoke-Logged -Summary ($(if ($BuildNumber) { "cd $localProjectDir && ./$deployScript $BuildNumber" } else { "cd $localProjectDir && ./$deployScript" })) -Action {
        Get-Command bash -ErrorAction Stop | Out-Null
        Push-Location $localProjectDir
        try {
            if ($BuildNumber) {
                & bash -lc "./$deployScript '$BuildNumber'"
            } else {
                & bash -lc "./$deployScript"
            }
        } finally {
            Pop-Location
        }
    }

    exit 0
}

if ($Sync) {
    $syncSource = Expand-LocalPath $config["TF_SYNC_SOURCE"]
    $syncDest = $config["TF_SYNC_DEST"]

    Invoke-Logged -Summary "prepare remote sync destination ${macHost}:$syncDest" -Action {
        & ssh $macHost "mkdir -p $syncDest"
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to prepare remote sync destination"
        }
    }

    if ($config.ContainsKey("TF_SYNC_FILES") -and $config["TF_SYNC_FILES"]) {
        foreach ($item in ($config["TF_SYNC_FILES"] -split '\s+')) {
            $sourceItem = Join-Path $syncSource $item
            Invoke-Logged -Summary "scp $sourceItem to ${macHost}:$syncDest/$item" -Action {
                & scp -r $sourceItem "${macHost}:$syncDest/$item"
                if ($LASTEXITCODE -ne 0) {
                    throw "Failed to copy $sourceItem"
                }
            }
        }
    } else {
        Get-ChildItem -LiteralPath $syncSource -Force | ForEach-Object {
            $sourceItem = $_.FullName
            Invoke-Logged -Summary "scp $sourceItem to ${macHost}:$syncDest/" -Action {
                & scp -r $sourceItem "${macHost}:$syncDest/"
                if ($LASTEXITCODE -ne 0) {
                    throw "Failed to copy $sourceItem"
                }
            }
        }
    }
}

$quotedProjectDir = Quote-Bash $projectDir
$quotedBuildNumber = if ($BuildNumber) { Quote-Bash $BuildNumber } else { $null }
$remoteCommand = if ($BuildNumber) { "cd $quotedProjectDir && export TF_PROJECT_DIR=$quotedProjectDir && ./$deployScript $quotedBuildNumber" } else { "cd $quotedProjectDir && export TF_PROJECT_DIR=$quotedProjectDir && ./$deployScript" }

Invoke-Logged -Summary "ssh $macHost <run $deployScript in $projectDir>" -Action {
    $pairs = @()
    foreach ($key in "TF_PROJECT_DIR","TF_DEPLOY_SCRIPT","TF_SCHEME","TF_XCODEPROJ","TF_IOS_DIR","TF_API_KEY","TF_API_ISSUER","TF_TEAM_ID","TF_KEYCHAIN","TF_KEYCHAIN_PASS") {
        if ($config.ContainsKey($key) -and $config[$key]) {
            $escaped = $config[$key].Replace("'", "'\''")
            $pairs += "$key='$escaped'"
        }
    }

    $prefix = if ($pairs.Count -gt 0) { ($pairs -join " ") + " " } else { "" }
    & ssh $macHost "$prefix bash -lc '$remoteCommand'"
    if ($LASTEXITCODE -ne 0) {
        throw "Remote deployment failed"
    }
}

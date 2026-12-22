[CmdletBinding()]
param(
    [Parameter()]
    [string]$Version,

    [Parameter()]
    [switch]$BypassAdmin
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Invoke-Spicetify {
    param (
        [Parameter(Mandatory = $true, Position = 0, ValueFromRemainingArguments = $true)]
        [string[]]$Arguments
    )
    
    $spicetifyArgs = @()
    if ($BypassAdmin) {
        $spicetifyArgs += "--bypass-admin"
    }
    $spicetifyArgs += $Arguments
    
    & nexitfy $spicetifyArgs
    return $LASTEXITCODE
}

function Invoke-SpicetifyWithOutput {
    param (
        [Parameter(Mandatory = $true, Position = 0, ValueFromRemainingArguments = $true)]
        [string[]]$Arguments
    )
    
    $spicetifyArgs = @()
    if ($BypassAdmin) {
        $spicetifyArgs += "--bypass-admin"
    }
    $spicetifyArgs += $Arguments
    
    $output = (& nexitfy $spicetifyArgs 2>&1 | Out-String).Trim()
    return @{
        Output = $output
        ExitCode = $LASTEXITCODE
    }
}

Write-Host -Object 'Setting up Nexitfy Marketplace...' -ForegroundColor 'Cyan'

if (-not (Get-Command -Name 'nexitfy' -ErrorAction 'SilentlyContinue')) {
    Write-Host -Object 'Nexitfy CLI not found. Installing the standalone CLI first...' -ForegroundColor 'Yellow'
    $cliInstallerPath = Join-Path ([System.IO.Path]::GetTempPath()) "nexitfy-cli-install-$([guid]::NewGuid().ToString('N')).ps1"
    try {
        Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/Xslma19A/Nexitfy/main/CLI/source/install.ps1' -UseBasicParsing -OutFile $cliInstallerPath
        & $cliInstallerPath
    } finally {
        Remove-Item -LiteralPath $cliInstallerPath -Force -ErrorAction SilentlyContinue
    }
    if (-not (Get-Command -Name 'nexitfy' -ErrorAction 'SilentlyContinue')) {
        throw 'Nexitfy CLI installation did not complete. Marketplace cannot continue without Nexitfy.'
    }
}

try {
    $result = Invoke-SpicetifyWithOutput "path" "userdata"
    if ($result.ExitCode -ne 0) {
        Write-Host -Object "Error from Nexitfy:" -ForegroundColor 'Red'
        Write-Host -Object $result.Output -ForegroundColor 'Red'
        return
    }
    $spiceUserDataPath = $result.Output
} catch {
    Write-Host -Object "Error running Nexitfy:" -ForegroundColor 'Red'
    Write-Host -Object $_.Exception.Message.Trim() -ForegroundColor 'Red'
    return
}

if (-not (Test-Path -Path $spiceUserDataPath -PathType 'Container' -ErrorAction 'SilentlyContinue')) {
    $spiceUserDataPath = "$env:APPDATA\Nexitfy"
}
$marketAppPath = "$spiceUserDataPath\CustomApps\marketplace"
$marketThemePath = "$spiceUserDataPath\Themes\marketplace"

$isThemeInstalled = $(
    Invoke-Spicetify "path" "-s" | Out-Null
    -not $LASTEXITCODE
)
$currentTheme = (Invoke-SpicetifyWithOutput "config" "current_theme").Output
$setTheme = $true

Write-Host -Object 'Preparing Marketplace installation...' -ForegroundColor 'Cyan'
$marketParentPath = Split-Path -Parent $marketAppPath
$marketArchivePath = Join-Path ([System.IO.Path]::GetTempPath()) "nexitfy-marketplace-$([guid]::NewGuid().ToString('N')).zip"
$checksumPath = "$marketArchivePath.SHA256SUMS"
$stagingRoot = Join-Path ([System.IO.Path]::GetTempPath()) "nexitfy-marketplace-$([guid]::NewGuid().ToString('N'))"
$backupPath = "$marketAppPath.previous"

try {
    $result = Invoke-SpicetifyWithOutput "path" "userdata"
    if ($result.ExitCode -ne 0) {
        throw "Failed to get Nexitfy path: $($result.Output)"
    }

    New-Item -Path $marketParentPath, $marketThemePath -ItemType Directory -Force -ErrorAction Stop | Out-Null

    if ($Version) {
        $targetVersion = $Version.TrimStart('v')
        if ($targetVersion -notmatch '^\d+\.\d+\.\d+$') {
            throw "Invalid Nexitfy Marketplace version: $Version. Expected format: 1.2.3"
        }
        $releaseTag = "marketplace-v$targetVersion"
    } else {
        Write-Host -Object 'Fetching the latest Nexitfy Marketplace version...' -ForegroundColor 'Cyan'
        $releases = Invoke-RestMethod -Uri 'https://api.github.com/repos/Xslma19A/Nexitfy/releases?per_page=100'
        $latestRelease = $releases |
            Where-Object { -not $_.draft -and -not $_.prerelease -and $_.tag_name -match '^marketplace-v\d+\.\d+\.\d+$' } |
            Sort-Object { [datetime]$_.published_at } -Descending |
            Select-Object -First 1
        if (-not $latestRelease) {
            throw 'No stable Nexitfy Marketplace release was found. CLI releases are intentionally ignored.'
        }
        $releaseTag = $latestRelease.tag_name
        $targetVersion = $releaseTag -replace '^marketplace-v', ''
    }

    $assetName = "nexitfy-marketplace-$targetVersion.zip"
    Write-Host -Object "Downloading Nexitfy Marketplace v$targetVersion..." -ForegroundColor 'Cyan'
    $releaseBase = "https://github.com/Xslma19A/Nexitfy/releases/download/$releaseTag"
    Invoke-WebRequest -Uri "$releaseBase/$assetName" -UseBasicParsing -OutFile $marketArchivePath
    Invoke-WebRequest -Uri "$releaseBase/SHA256SUMS" -UseBasicParsing -OutFile $checksumPath

    $checksumPattern = '^\s*([0-9a-fA-F]{64})\s+\*?' + [regex]::Escape($assetName) + '\s*$'
    $checksumEntry = Get-Content -LiteralPath $checksumPath | Where-Object {
        $_ -match $checksumPattern
    } | Select-Object -First 1
    if (-not $checksumEntry) {
        throw 'SHA256 checksum for $assetName was not found in the Marketplace release.'
    }
    $expectedHash = [regex]::Match($checksumEntry, $checksumPattern).Groups[1].Value
    $actualHash = (Get-FileHash -LiteralPath $marketArchivePath -Algorithm SHA256).Hash
    if (-not [string]::Equals($expectedHash, $actualHash, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Marketplace ZIP checksum verification failed; the existing installation was left untouched.'
    }

    if ((Get-Item -LiteralPath $marketArchivePath).Length -gt 100MB) {
        throw 'Marketplace archive exceeds the 100 MiB safety limit.'
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($marketArchivePath)
    try {
        foreach ($entry in $zip.Entries) {
            $entryName = $entry.FullName.Replace('\', '/')
            if ($entryName.StartsWith('/') -or $entryName -match '(^|/)\.\.(/|$)' -or $entryName -match '^[A-Za-z]:') {
                throw "Marketplace archive contains an unsafe path: $($entry.FullName)"
            }
            $unixMode = ($entry.ExternalAttributes -shr 16) -band 0xF000
            if ($unixMode -eq 0xA000) {
                throw "Marketplace archive contains a symbolic link: $($entry.FullName)"
            }
        }
    } finally {
        $zip.Dispose()
    }

    New-Item -Path $stagingRoot -ItemType Directory -Force | Out-Null
    Write-Host -Object 'Extracting verified Marketplace archive...' -ForegroundColor 'Cyan'
    Expand-Archive -Path $marketArchivePath -DestinationPath $stagingRoot -Force
    $stagedMarketplace = Join-Path $stagingRoot 'marketplace-dist'
    if (-not (Test-Path -LiteralPath (Join-Path $stagedMarketplace 'index.js') -PathType Leaf)) {
        throw 'Marketplace archive is missing marketplace-dist/index.js.'
    }

    Remove-Item -LiteralPath $backupPath -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $marketAppPath) {
        Move-Item -LiteralPath $marketAppPath -Destination $backupPath -ErrorAction Stop
    }
    try {
        Move-Item -LiteralPath $stagedMarketplace -Destination $marketAppPath -ErrorAction Stop
    } catch {
        if (Test-Path -LiteralPath $backupPath) {
            Move-Item -LiteralPath $backupPath -Destination $marketAppPath -ErrorAction SilentlyContinue
        }
        throw
    }
    Remove-Item -LiteralPath $backupPath -Recurse -Force -ErrorAction SilentlyContinue
} catch {
    Write-Host -Object "Marketplace installation failed: $($_.Exception.Message.Trim())" -ForegroundColor 'Red'
    return
} finally {
    Remove-Item -LiteralPath $marketArchivePath, $checksumPath, $stagingRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Invoke-Spicetify "config" "custom_apps" "spicetify-nexitfy-marketplace-" "-q"
Invoke-Spicetify "config" "custom_apps" "marketplace"
Invoke-Spicetify "config" "inject_css" "1" "replace_colors" "1"

Write-Host -Object 'Downloading placeholder theme...' -ForegroundColor 'Cyan'
$Parameters = @{
  Uri             = 'https://raw.githubusercontent.com/Xslma19A/Nexitfy/main/Marketplace/source/resources/color.ini'
  UseBasicParsing = $true
  OutFile         = "$marketThemePath\color.ini"
}
if (-not (Test-Path -LiteralPath "$marketThemePath\color.ini" -PathType Leaf)) {
    Invoke-WebRequest @Parameters
}

Write-Host -Object 'Applying...' -ForegroundColor 'Cyan'
if ($isThemeInstalled -and ($currentTheme -ne 'marketplace')) {
    $Host.UI.RawUI.Flushinputbuffer()
    $choice = $Host.UI.PromptForChoice(
        'Local theme found',
        'Do you want to replace it with a placeholder to install themes from the Marketplace?',
        ('&Yes', '&No'),
        0
    )
    if ($choice -eq 1) { $setTheme = $false }
}
if ($setTheme) {
    Invoke-Spicetify "config" "current_theme" "marketplace"
}
Invoke-Spicetify "backup"
Invoke-Spicetify "apply"

Write-Host -Object 'Done!' -ForegroundColor 'Green'
Write-Host -Object 'If nothing has happened, check the messages above for errors'
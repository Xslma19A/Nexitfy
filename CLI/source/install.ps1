[CmdletBinding()]
param(
  [Parameter()]
  [string]$Version,

  [Parameter()]
  [switch]$InstallMarketplace
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

#region Variables
$spicetifyFolderPath = "$env:APPDATA\Nexitfy"
$spicetifyOldFolderPath = "$HOME\nexitfy-cli"
#endregion Variables

#region Functions
function Write-Success {
  [CmdletBinding()]
  param ()
  process {
    Write-Host -Object ' > OK' -ForegroundColor 'Green'
  }
}

function Write-Unsuccess {
  [CmdletBinding()]
  param ()
  process {
    Write-Host -Object ' > ERROR' -ForegroundColor 'Red'
  }
}

function Test-Admin {
  [CmdletBinding()]
  param ()
  begin {
    Write-Host -Object "Checking if the script is not being run as administrator..." -NoNewline
  }
  process {
    $currentUser = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    -not $currentUser.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
  }
}

function Test-PowerShellVersion {
  [CmdletBinding()]
  param ()
  begin {
    $PSMinVersion = [version]'5.1'
  }
  process {
    Write-Host -Object 'Checking if your PowerShell version is compatible...' -NoNewline
    $PSVersionTable.PSVersion -ge $PSMinVersion
  }
}

function Move-OldSpicetifyFolder {
  [CmdletBinding()]
  param ()
  process {
    if (Test-Path -Path $spicetifyOldFolderPath) {
      Write-Host -Object 'Moving the old spicetify folder...' -NoNewline
      Copy-Item -Path "$spicetifyOldFolderPath\*" -Destination $spicetifyFolderPath -Recurse -Force
      Remove-Item -Path $spicetifyOldFolderPath -Recurse -Force
      Write-Success
    }
  }
}

function Copy-MissingFiles {
  [CmdletBinding()]
  param (
    [Parameter(Mandatory = $true)]
    [string]$SourceDirectory,

    [Parameter(Mandatory = $true)]
    [string]$DestinationDirectory
  )

  if (-not (Test-Path -LiteralPath $SourceDirectory -PathType Container)) {
    return
  }

  $sourceRoot = (Get-Item -LiteralPath $SourceDirectory).FullName.TrimEnd([char[]]@( [char]92, [char]47 ))
  foreach ($sourceFile in Get-ChildItem -LiteralPath $sourceRoot -File -Recurse -Force) {
    $relativePath = $sourceFile.FullName.Substring($sourceRoot.Length)
    $relativePath = $relativePath.TrimStart([char[]]@( [char]92, [char]47 ))
    $destinationFile = Join-Path $DestinationDirectory $relativePath

    # Never overwrite an existing theme, extension, or custom app file.
    if (Test-Path -LiteralPath $destinationFile) {
      continue
    }

    $destinationParent = Split-Path -Parent $destinationFile
    New-Item -Path $destinationParent -ItemType Directory -Force | Out-Null
    if (-not (Test-Path -LiteralPath $destinationFile)) {
      Copy-Item -LiteralPath $sourceFile.FullName -Destination $destinationFile -ErrorAction Stop
    }
  }
}

function Get-Spicetify {
  [CmdletBinding()]
  param ()
  begin {
    $processorArchitecture = $env:PROCESSOR_ARCHITEW6432
    if (-not $processorArchitecture) { $processorArchitecture = $env:PROCESSOR_ARCHITECTURE }

    switch ($processorArchitecture) {
      'AMD64' { $architecture = 'x64' }
      'ARM64' { $architecture = 'arm64' }
      default { $architecture = 'x32' }
    }

    if ($Version) {
      $targetVersion = $Version.TrimStart('v')
      if ($targetVersion -notmatch '^\d+\.\d+\.\d+$') {
        throw "Invalid Nexitfy CLI version: $Version. Expected format: 1.2.3"
      }
      $script:releaseTag = "cli-v$targetVersion"
    }
    else {
      Write-Host -Object 'Fetching the latest Nexitfy CLI version...' -NoNewline
      $releases = Invoke-RestMethod -Uri 'https://api.github.com/repos/Xslma19A/Nexitfy/releases?per_page=100'
      $latestRelease = $releases |
        Where-Object { -not $_.draft -and -not $_.prerelease -and $_.tag_name -match '^cli-v\d+\.\d+\.\d+$' } |
        Sort-Object { [datetime]$_.published_at } -Descending |
        Select-Object -First 1
      if (-not $latestRelease) {
        throw 'No stable Nexitfy CLI release was found. Marketplace releases are intentionally ignored.'
      }
      $script:releaseTag = $latestRelease.tag_name
      $targetVersion = $script:releaseTag -replace '^cli-v', ''
      Write-Success
    }

    $archivePath = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "nexitfy-$([guid]::NewGuid().ToString('N')).zip")
    $checksumPath = "$archivePath.SHA256SUMS"
  }
  process {
    Write-Host -Object "Downloading Nexitfy v$targetVersion..." -NoNewline
    $assetName = "nexitfy-$targetVersion-windows-$architecture.zip"
    $assetUri = "https://github.com/Xslma19A/Nexitfy/releases/download/$script:releaseTag/$assetName"
    Invoke-WebRequest -Uri $assetUri -UseBasicParsing -OutFile $archivePath
    Invoke-WebRequest -Uri "https://github.com/Xslma19A/Nexitfy/releases/download/$script:releaseTag/SHA256SUMS" -UseBasicParsing -OutFile $checksumPath

    $checksumPattern = '^\s*([0-9a-fA-F]{64})\s+\*?' + [regex]::Escape($assetName) + '\s*$'
    $checksumEntry = Get-Content -LiteralPath $checksumPath | Where-Object {
      $_ -match $checksumPattern
    } | Select-Object -First 1
    if (-not $checksumEntry) {
      Remove-Item -LiteralPath $archivePath, $checksumPath -Force -ErrorAction SilentlyContinue
      throw "SHA256 checksum for $assetName was not found in the release."
    }

    $expectedHash = [regex]::Match($checksumEntry, $checksumPattern).Groups[1].Value
    $actualHash = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash
    if (-not [string]::Equals($expectedHash, $actualHash, [StringComparison]::OrdinalIgnoreCase)) {
      Remove-Item -LiteralPath $archivePath, $checksumPath -Force -ErrorAction SilentlyContinue
      throw "SHA256 verification failed for $assetName. The archive will not be installed."
    }
    if ((Get-Item -LiteralPath $archivePath).Length -gt 100MB) {
      Remove-Item -LiteralPath $archivePath, $checksumPath -Force -ErrorAction SilentlyContinue
      throw 'Nexitfy release archive exceeds the 100 MiB safety limit.'
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($archivePath)
    try {
      $hasExecutable = $false
      $jsHelperEntries = @{}
      $requiredJsHelperEntries = @(
        'jsHelper/homeConfig.js',
        'jsHelper/expFeatures.js',
        'jsHelper/sidebarConfig.js',
        'jsHelper/spicetifyWrapper.js'
      )
      foreach ($entry in $zip.Entries) {
        $entryName = $entry.FullName.Replace('\', '/')
        if ($entryName.StartsWith('/') -or $entryName -match '(^|/)\.\.(/|$)' -or $entryName -match '^[A-Za-z]:') {
          throw "Nexitfy archive contains an unsafe path: $($entry.FullName)"
        }
        $unixMode = ($entry.ExternalAttributes -shr 16) -band 0xF000
        if ($unixMode -eq 0xA000) {
          throw "Nexitfy archive contains a symbolic link: $($entry.FullName)"
        }
        if ($entryName -eq 'nexitfy.exe') { $hasExecutable = $true }
        if ($entryName -in $requiredJsHelperEntries) { $jsHelperEntries[$entryName] = $true }
      }
      if (-not $hasExecutable) {
        throw 'Nexitfy archive does not contain nexitfy.exe.'
      }
      foreach ($requiredEntry in $requiredJsHelperEntries) {
        if (-not $jsHelperEntries.ContainsKey($requiredEntry)) {
          throw "Nexitfy archive is missing required runtime asset: $requiredEntry"
        }
      }
    } finally {
      $zip.Dispose()
    }

    Remove-Item -LiteralPath $checksumPath -Force
    Write-Success
  }
  end {
    $archivePath
  }
}

function Add-SpicetifyToPath {
  [CmdletBinding()]
  param ()
  begin {
    Write-Host -Object 'Making Nexitfy available in the PATH...' -NoNewline
    $user = [EnvironmentVariableTarget]::User
    $path = [Environment]::GetEnvironmentVariable('PATH', $user)
  }
  process {
    $path = $path -replace "$([regex]::Escape($spicetifyOldFolderPath))\\*;*", ''
    if ($path -notlike "*$spicetifyFolderPath*") {
      $path = "$path;$spicetifyFolderPath"
    }
  }
  end {
    [Environment]::SetEnvironmentVariable('PATH', $path, $user)
    if (($env:PATH -split ';') -notcontains $spicetifyFolderPath) {
      $env:PATH = "$env:PATH;$spicetifyFolderPath"
    }
    Write-Success
  }
}

function Install-Spicetify {
  [CmdletBinding()]
  param ()
  begin {
    Write-Host -Object 'Installing Nexitfy...'
  }
  process {
    $archivePath = Get-Spicetify
    $stagingPath = Join-Path ([System.IO.Path]::GetTempPath()) "nexitfy-stage-$([guid]::NewGuid().ToString('N'))"
    $newExePath = Join-Path $spicetifyFolderPath 'nexitfy.exe.new'
    $oldExePath = Join-Path $spicetifyFolderPath 'nexitfy.exe.old'
    $newCssPath = Join-Path $spicetifyFolderPath 'css-map.json.new'
    $oldCssPath = Join-Path $spicetifyFolderPath 'css-map.json.old'
    $newJsHelperPath = Join-Path $spicetifyFolderPath 'jsHelper.new'
    $oldJsHelperPath = Join-Path $spicetifyFolderPath 'jsHelper.old'

    try {
      New-Item -Path $stagingPath -ItemType Directory -Force | Out-Null
      Expand-Archive -LiteralPath $archivePath -DestinationPath $stagingPath -Force
      $stagedExePath = Join-Path $stagingPath 'nexitfy.exe'
      $stagedCssPath = Join-Path $stagingPath 'css-map.json'
      $stagedJsHelperPath = Join-Path $stagingPath 'jsHelper'
      if (-not (Test-Path -LiteralPath $stagedExePath -PathType Leaf)) {
        throw 'Verified Nexitfy archive did not extract a regular nexitfy.exe file.'
      }
      foreach ($file in @('homeConfig.js', 'expFeatures.js', 'sidebarConfig.js', 'spicetifyWrapper.js')) {
        if (-not (Test-Path -LiteralPath (Join-Path $stagedJsHelperPath $file) -PathType Leaf)) {
          throw "Verified Nexitfy archive is missing jsHelper/$file."
        }
      }

      New-Item -Path $spicetifyFolderPath -ItemType Directory -Force | Out-Null
      Copy-Item -LiteralPath $stagedExePath -Destination $newExePath -Force
      if (Test-Path -LiteralPath $stagedCssPath -PathType Leaf) {
        Copy-Item -LiteralPath $stagedCssPath -Destination $newCssPath -Force
      }
      Remove-Item -LiteralPath $newJsHelperPath -Recurse -Force -ErrorAction SilentlyContinue
      Copy-Item -LiteralPath $stagedJsHelperPath -Destination $newJsHelperPath -Recurse -Force

      Remove-Item -LiteralPath $oldExePath, $oldCssPath -Force -ErrorAction SilentlyContinue
      if (Test-Path -LiteralPath (Join-Path $spicetifyFolderPath 'nexitfy.exe')) {
        Move-Item -LiteralPath (Join-Path $spicetifyFolderPath 'nexitfy.exe') -Destination $oldExePath -Force
      }
      try {
        Move-Item -LiteralPath $newExePath -Destination (Join-Path $spicetifyFolderPath 'nexitfy.exe') -Force
      } catch {
        if (Test-Path -LiteralPath $oldExePath) {
          Move-Item -LiteralPath $oldExePath -Destination (Join-Path $spicetifyFolderPath 'nexitfy.exe') -Force
        }
        throw
      }

      $cssPath = Join-Path $spicetifyFolderPath 'css-map.json'
      $cssHadOriginal = Test-Path -LiteralPath $cssPath -PathType Leaf
      $cssWasReplaced = $false
      if (Test-Path -LiteralPath $newCssPath) {
        try {
          if ($cssHadOriginal) {
            Move-Item -LiteralPath $cssPath -Destination $oldCssPath -Force
          }
          Move-Item -LiteralPath $newCssPath -Destination $cssPath -Force
          $cssWasReplaced = $true
        } catch {
          Remove-Item -LiteralPath (Join-Path $spicetifyFolderPath 'nexitfy.exe') -Force -ErrorAction SilentlyContinue
          if (Test-Path -LiteralPath $oldExePath) {
            Move-Item -LiteralPath $oldExePath -Destination (Join-Path $spicetifyFolderPath 'nexitfy.exe') -Force
          }
          if (Test-Path -LiteralPath $oldCssPath) {
            Remove-Item -LiteralPath $cssPath -Force -ErrorAction SilentlyContinue
            Move-Item -LiteralPath $oldCssPath -Destination $cssPath -Force
          } elseif (-not $cssHadOriginal) {
            Remove-Item -LiteralPath $cssPath -Force -ErrorAction SilentlyContinue
          }
          throw
        }
      }

      $jsHelperPath = Join-Path $spicetifyFolderPath 'jsHelper'
      Remove-Item -LiteralPath $oldJsHelperPath -Recurse -Force -ErrorAction SilentlyContinue
      $jsHelperMoved = $false
      $newJsHelperMoveAttempted = $false
      try {
        if (Test-Path -LiteralPath $jsHelperPath) {
          Move-Item -LiteralPath $jsHelperPath -Destination $oldJsHelperPath -Force
          $jsHelperMoved = $true
        }
        $newJsHelperMoveAttempted = $true
        Move-Item -LiteralPath $newJsHelperPath -Destination $jsHelperPath -Force
      } catch {
        if ($newJsHelperMoveAttempted) {
          Remove-Item -LiteralPath $jsHelperPath -Recurse -Force -ErrorAction SilentlyContinue
        }
        if ($jsHelperMoved -and (Test-Path -LiteralPath $oldJsHelperPath)) {
          Move-Item -LiteralPath $oldJsHelperPath -Destination $jsHelperPath -Force
        }
        Remove-Item -LiteralPath (Join-Path $spicetifyFolderPath 'nexitfy.exe') -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $oldExePath) {
          Move-Item -LiteralPath $oldExePath -Destination (Join-Path $spicetifyFolderPath 'nexitfy.exe') -Force
        }
        if ($cssWasReplaced) {
          Remove-Item -LiteralPath $cssPath -Force -ErrorAction SilentlyContinue
          if ($cssHadOriginal -and (Test-Path -LiteralPath $oldCssPath)) {
            Move-Item -LiteralPath $oldCssPath -Destination $cssPath -Force
          }
        }
        throw
      }

      Remove-Item -LiteralPath $oldExePath, $oldCssPath -Force -ErrorAction SilentlyContinue
      Remove-Item -LiteralPath $oldJsHelperPath -Recurse -Force -ErrorAction SilentlyContinue

      foreach ($directory in @('Themes', 'Extensions', 'CustomApps')) {
        try {
          $sourceDirectory = Join-Path $stagingPath $directory
          $destinationDirectory = Join-Path $spicetifyFolderPath $directory
          Copy-MissingFiles -SourceDirectory $sourceDirectory -DestinationDirectory $destinationDirectory
        } catch {
          Write-Warning "Could not add bundled $directory resources: $($_.Exception.Message)"
        }
      }

      Add-SpicetifyToPath
      Write-Success
      Write-Host -Object 'Installed Nexitfy runtime helpers.' -ForegroundColor 'Green'
    } finally {
      Remove-Item -LiteralPath $archivePath, $stagingPath, $newExePath, $newCssPath, $newJsHelperPath -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
  end {
    Write-Host -Object 'Nexitfy was successfully installed!' -ForegroundColor 'Green'
  }
}
#endregion Functions

#region Main
#region Checks
if (-not (Test-PowerShellVersion)) {
  Write-Unsuccess
  Write-Warning -Message 'PowerShell 5.1 or higher is required to run this script'
  Write-Warning -Message "You are running PowerShell $($PSVersionTable.PSVersion)"
  Write-Host -Object 'PowerShell 5.1 install guide:'
  Write-Host -Object 'https://learn.microsoft.com/skypeforbusiness/set-up-your-computer-for-windows-powershell/download-and-install-windows-powershell-5-1'
  Write-Host -Object 'PowerShell 7 install guide:'
  Write-Host -Object 'https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-windows'
  Pause
  exit
}
else {
  Write-Success
}
if (-not (Test-Admin)) {
  Write-Unsuccess
  Write-Warning -Message "The script was run as administrator. This can result in problems with the installation process or unexpected behavior. Do not continue if you do not know what you are doing."
  $Host.UI.RawUI.Flushinputbuffer()
  $choices = [System.Management.Automation.Host.ChoiceDescription[]] @(
    (New-Object System.Management.Automation.Host.ChoiceDescription '&Yes', 'Abort installation.'),
    (New-Object System.Management.Automation.Host.ChoiceDescription '&No', 'Resume installation.')
  )
  $choice = $Host.UI.PromptForChoice('', 'Do you want to abort the installation process?', $choices, 0)
  if ($choice -eq 0) {
    Write-Host -Object 'Nexitfy installation aborted' -ForegroundColor 'Yellow'
    Pause
    exit
  }
}
else {
  Write-Success
}
#endregion Checks

#region Spicetify
$installedSpicetify = Join-Path -Path $spicetifyFolderPath -ChildPath 'nexitfy.exe'
if (-not (Test-Path -LiteralPath $installedSpicetify -PathType Leaf)) {
  $installedCommand = Get-Command -Name 'nexitfy' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($installedCommand) {
    $installedSpicetify = $installedCommand.Source
  }
  else {
    $installedSpicetify = $null
  }
}

if ($installedSpicetify) {
  $Host.UI.RawUI.Flushinputbuffer()
  $choices = [System.Management.Automation.Host.ChoiceDescription[]] @(
    (New-Object System.Management.Automation.Host.ChoiceDescription '&Yes', 'Run nexitfy update.'),
    (New-Object System.Management.Automation.Host.ChoiceDescription '&No', 'Continue with installation.')
  )
  $choice = $Host.UI.PromptForChoice('', 'Nexitfy is already installed. Do you want to repair your installation?', $choices, 0)
  if ($choice -eq 0) {
    & $installedSpicetify update
    if ($LASTEXITCODE -ne 0) {
      throw "Nexitfy update failed with exit code $LASTEXITCODE."
    }
    return
  }
}

Move-OldSpicetifyFolder
Install-Spicetify
Write-Host -Object "`nRun" -NoNewline
Write-Host -Object ' nexitfy -h ' -NoNewline -ForegroundColor 'Cyan'
Write-Host -Object 'to get started'
#endregion Spicetify

#region Optional Marketplace
if ($InstallMarketplace) {
  Write-Host -Object 'Installing the separate Nexitfy Marketplace product...' -ForegroundColor 'Cyan'
  $marketInstallerPath = Join-Path ([System.IO.Path]::GetTempPath()) "nexitfy-marketplace-install-$([guid]::NewGuid().ToString('N')).ps1"
  try {
    Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/Xslma19A/Nexitfy/main/Marketplace/source/resources/install.ps1' -UseBasicParsing -OutFile $marketInstallerPath
    & $marketInstallerPath
  } finally {
    Remove-Item -LiteralPath $marketInstallerPath -Force -ErrorAction SilentlyContinue
  }
} else {
  Write-Host -Object 'Nexitfy CLI is installed independently. To install or update Marketplace, run its PowerShell installer:' -ForegroundColor 'Cyan'
  Write-Host -Object 'irm https://raw.githubusercontent.com/Xslma19A/Nexitfy/main/Marketplace/source/resources/install.ps1 | iex' -ForegroundColor 'Gray'
}
#endregion Optional Marketplace
#endregion Main

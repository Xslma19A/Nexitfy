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

    if ($v) {
      if ($v -match '^\d+\.\d+\.\d+$') {
        $targetVersion = $v
      }
      else {
        throw "Invalid Nexitfy version: $v. Expected format: 1.2.3"
      }
    }
    else {
      Write-Host -Object 'Fetching the latest Nexitfy version...' -NoNewline
      $latestRelease = Invoke-RestMethod -Uri 'https://api.github.com/repos/Xslma19A/Nexitfy/releases/latest'
      if ($latestRelease.tag_name -notmatch '^v(\d+\.\d+\.\d+)$') {
        throw 'GitHub returned an invalid Nexitfy release tag.'
      }
      $targetVersion = $Matches[1]
      Write-Success
    }

    $archivePath = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "nexitfy-$([guid]::NewGuid().ToString('N')).zip")
    $checksumPath = "$archivePath.SHA256SUMS"
  }
  process {
    Write-Host -Object "Downloading Nexitfy v$targetVersion..." -NoNewline
    $assetName = "nexitfy-$targetVersion-windows-$architecture.zip"
    $assetUri = "https://github.com/Xslma19A/Nexitfy/releases/download/v$targetVersion/$assetName"
    Invoke-WebRequest -Uri $assetUri -UseBasicParsing -OutFile $archivePath
    Invoke-WebRequest -Uri "https://github.com/Xslma19A/Nexitfy/releases/download/v$targetVersion/SHA256SUMS" -UseBasicParsing -OutFile $checksumPath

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
    Write-Host -Object 'Extracting Nexitfy...' -NoNewline
    Expand-Archive -Path $archivePath -DestinationPath $spicetifyFolderPath -Force
    Write-Success
    Add-SpicetifyToPath
  }
  end {
    Remove-Item -Path $archivePath -Force -ErrorAction 'SilentlyContinue'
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

#region Marketplace
$Host.UI.RawUI.Flushinputbuffer()
$choices = [System.Management.Automation.Host.ChoiceDescription[]] @(
    (New-Object System.Management.Automation.Host.ChoiceDescription "&Yes", "Install Nexitfy Marketplace."),
    (New-Object System.Management.Automation.Host.ChoiceDescription "&No", "Do not install Nexitfy Marketplace.")
)
$choice = $Host.UI.PromptForChoice('', "`nDo you also want to install Nexitfy Marketplace? It will become available within the Spotify client, where you can easily install themes and extensions.", $choices, 0)
if ($choice -eq 1) {
  Write-Host -Object 'Nexitfy Marketplace installation aborted' -ForegroundColor 'Yellow'
}
else {
  Write-Host -Object 'Starting the Nexitfy Marketplace installation script..'
  $Parameters = @{
    Uri             = 'https://raw.githubusercontent.com/Xslma19A/Nexitfy/main/Marketplace/source/resources/install.ps1'
    UseBasicParsing = $true
  }
  $marketInstallerPath = Join-Path ([System.IO.Path]::GetTempPath()) "nexitfy-marketplace-install-$([guid]::NewGuid().ToString('N')).ps1"
  try {
    Invoke-WebRequest -Uri $Parameters.Uri -UseBasicParsing -OutFile $marketInstallerPath
    & $marketInstallerPath
  } finally {
    Remove-Item -LiteralPath $marketInstallerPath -Force -ErrorAction SilentlyContinue
  }
}
#endregion Marketplace
#endregion Main
) {
        throw 'GitHub returned an invalid Nexitfy release tag.'
      }
      $targetVersion = $Matches[1]
      Write-Success
    }
    $archivePath = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "nexitfy.zip")
  }
  process {
    Write-Host -Object "Downloading Nexitfy v$targetVersion..." -NoNewline
    $Parameters = @{
      Uri            = "https://github.com/Xslma19A/Nexitfy/releases/download/v$targetVersion/nexitfy-$targetVersion-windows-$architecture.zip"
      UseBasicParsing = $true
      OutFile        = $archivePath
    }
    Invoke-WebRequest @Parameters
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
    Write-Host -Object 'Extracting Nexitfy...' -NoNewline
    Expand-Archive -Path $archivePath -DestinationPath $spicetifyFolderPath -Force
    Write-Success
    Add-SpicetifyToPath
  }
  end {
    Remove-Item -Path $archivePath -Force -ErrorAction 'SilentlyContinue'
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

#region Marketplace
$Host.UI.RawUI.Flushinputbuffer()
$choices = [System.Management.Automation.Host.ChoiceDescription[]] @(
    (New-Object System.Management.Automation.Host.ChoiceDescription "&Yes", "Install Nexitfy Marketplace."),
    (New-Object System.Management.Automation.Host.ChoiceDescription "&No", "Do not install Nexitfy Marketplace.")
)
$choice = $Host.UI.PromptForChoice('', "`nDo you also want to install Nexitfy Marketplace? It will become available within the Spotify client, where you can easily install themes and extensions.", $choices, 0)
if ($choice -eq 1) {
  Write-Host -Object 'Nexitfy Marketplace installation aborted' -ForegroundColor 'Yellow'
}
else {
  Write-Host -Object 'Starting the Nexitfy Marketplace installation script..'
  $Parameters = @{
    Uri             = 'https://raw.githubusercontent.com/Xslma19A/Nexitfy/main/Marketplace/source/resources/install.ps1'
    UseBasicParsing = $true
  }
  $marketInstallerPath = Join-Path ([System.IO.Path]::GetTempPath()) "nexitfy-marketplace-install-$([guid]::NewGuid().ToString('N')).ps1"
  try {
    Invoke-WebRequest -Uri $Parameters.Uri -UseBasicParsing -OutFile $marketInstallerPath
    & $marketInstallerPath
  } finally {
    Remove-Item -LiteralPath $marketInstallerPath -Force -ErrorAction SilentlyContinue
  }
}
#endregion Marketplace
#endregion Main

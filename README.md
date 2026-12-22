# Nexitfy

Nexitfy is an independently maintained Spotify customization toolkit derived from Spicetify CLI and Spicetify Marketplace. It is maintained under this GitHub account and is not affiliated with Spotify or the upstream Spicetify maintainers.

## Two independent products

This repository contains two separately versioned products. They can be installed, downloaded, and updated independently:

- **Nexitfy CLI** — the command-line engine for applying Spotify customization.
- **Nexitfy Marketplace** — the Spotify custom app that browses and installs themes, extensions, snippets, and custom apps.

The CLI installer does not install Marketplace by default. Marketplace can also install the CLI first when it is missing. To install both in one PowerShell session, run the CLI installer with `-InstallMarketplace`.

## Install on Windows with PowerShell

Open a normal, non-Administrator PowerShell window.

Install or update Nexitfy CLI:

```powershell
irm https://raw.githubusercontent.com/Xslma19A/Nexitfy/main/CLI/source/install.ps1 | iex
```

Install or update Nexitfy Marketplace separately:

```powershell
irm https://raw.githubusercontent.com/Xslma19A/Nexitfy/main/Marketplace/source/resources/install.ps1 | iex
```

Install both in one operation:

```powershell
$installer = Join-Path $env:TEMP "nexitfy-install.ps1"
Invoke-WebRequest "https://raw.githubusercontent.com/Xslma19A/Nexitfy/main/CLI/source/install.ps1" -OutFile $installer
& $installer -InstallMarketplace
Remove-Item $installer -Force
```

## Update independently

Update only the CLI:

```powershell
nexitfy update
```

Update only Marketplace by running its PowerShell installer command again:

```powershell
irm https://raw.githubusercontent.com/Xslma19A/Nexitfy/main/Marketplace/source/resources/install.ps1 | iex
```

Both installers download the latest stable release for their own product, verify its SHA-256 checksum, validate the archive paths, stage the files, and preserve the previous Marketplace installation if replacement fails.

## Separate release channels

- CLI release tags use `cli-vX.Y.Z` and are built by `.github/workflows/release.yml`.
- Marketplace release tags use `marketplace-vX.Y.Z` and are built by `.github/workflows/marketplace-release.yml`.

Publishing a CLI release does not publish or update Marketplace. Publishing a Marketplace release does not publish or update the CLI. The installers filter by their own tag prefixes and do not rely on GitHub's shared `/releases/latest` endpoint.

## Marketplace catalog

The Marketplace catalog is a checked-in snapshot. Updating the Marketplace application updates its code and bundled app version; it does not automatically refresh the snapshot or fetch new repositories at runtime. A later catalog refresh must be deliberately reviewed and committed as a source change.

The frozen catalog currently contains the repository and manifest snapshot documented in the source tree. Some external preview/style/code URLs remain hosted by their original publishers and can change independently.

## Source layout

- `CLI/source/` — Go CLI, bundled assets, and the CLI PowerShell/shell installer.
- `Marketplace/source/` — Marketplace custom-app source and build configuration.
- `Marketplace/source/resources/` — standalone Marketplace installers and bundled resources.
- `.github/workflows/` — CI, CodeQL, and independent product release workflows.

## Build

CLI (Go version specified in `CLI/source/go.mod`):

```sh
cd CLI/source
go build -o nexitfy .
```

Marketplace:

```sh
cd Marketplace/source
pnpm install --frozen-lockfile
pnpm type-check
pnpm build:local
```

## Attribution and licenses

Nexitfy is derived from Spicetify CLI and Spicetify Marketplace. Original license files and notices are retained in their respective source directories. Review the included licenses before redistributing the project.

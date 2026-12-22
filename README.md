# Nexitfy

Nexitfy is an independently maintained Spotify customization toolkit derived from Spicetify CLI and Spicetify Marketplace. The repository is being migrated to Nexitfy-owned branding, release endpoints, installers, and Marketplace resources.

## Layout
- `CLI/source/` — Go CLI source and bundled assets.
- `Marketplace/source/` — Marketplace custom-app source.
- `.github/workflows/` — Nexitfy CI and Windows release packaging.

## Current status
- [x] Import both upstream source trees into one monorepo layout.
- [x] Repoint CLI release checks and Marketplace release/resource URLs to this repository.
- [x] Rebrand installer paths and executable name to `nexitfy`.
- [x] Add Nexitfy CI, cross-platform build checks, and CodeQL analysis.
- [x] Merge installer, updater, archive-extraction, and Marketplace README hardening into `main`.
- [x] Publish the initial `v1.0.0` release.
- [x] Configure new releases to include a `SHA256SUMS` manifest for every CLI and Marketplace archive.
- [ ] Publish a new checksummed release (the existing `v1.0.0` release does not contain `SHA256SUMS` and is rejected by the hardened installers).
- [ ] Test installation and update flow on a clean Windows machine.

SHA-256 manifests detect accidental or malicious asset changes only when the manifest is trusted. They are not digital signatures. Nexitfy does not yet have an Authenticode signing identity, so Windows may still show an unknown-publisher warning.

The Marketplace catalog is currently discovered dynamically from GitHub topics. It is not yet frozen to a verified historical snapshot of the old Marketplace catalog.

## Build
CLI (Go 1.26+):
```sh
cd CLI/source
go build -o nexitfy .
```

Marketplace (Node 22+, pnpm 10):
```sh
cd Marketplace/source
pnpm install --frozen-lockfile
pnpm type-check
pnpm build:local
```

## Attribution and licenses
Nexitfy is derived from Spicetify CLI and Spicetify Marketplace. Original license files and notices are retained in each source directory. Nexitfy is not affiliated with Spotify or the upstream Spicetify maintainers. Check the included licenses before redistribution.

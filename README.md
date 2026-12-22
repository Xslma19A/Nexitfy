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
- [x] Add Nexitfy CI and Windows release packaging workflows.
- [x] Run CI on GitHub; CLI build and Marketplace type-check/build pass.
- [ ] Publish the first Nexitfy release after validating installer packaging.
- [ ] Test installation and update flow on a clean Windows machine.

A release is not considered ready until the GitHub Actions builds and clean-install tests pass.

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

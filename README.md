# Nexitfy

Nexitfy is an independently maintained Spotify customization toolkit derived from Spicetify CLI and Spicetify Marketplace. The repository is being migrated to Nexitfy-owned branding, release endpoints, installers, and Marketplace resources.

## Layout
- `CLI/source/` — Go CLI source and bundled assets.
- `Marketplace/source/` — Marketplace custom-app source.
- `.github/workflows/` — Nexitfy CI and Windows release packaging workflows.

## Current status
- [x] Import both upstream source trees into one monorepo layout.
- [x] Repoint CLI release checks and Marketplace release/resource URLs to this repository.
- [x] Rebrand installer paths and executable name to `nexitfy`.
- [x] Add Nexitfy CI and Windows release packaging workflows.
- [ ] Run CI on GitHub and fix any build/type-check failures.
- [ ] Publish the first verified Nexitfy release.
- [ ] Test installation and update flow on a clean Windows machine.

A release is not considered ready until the GitHub Actions builds and clean-install tests pass.

## Attribution and licenses
Nexitfy is derived from Spicetify CLI and Spicetify Marketplace. Original license files and notices are retained in each source directory. Nexitfy is not affiliated with Spotify or the upstream Spicetify maintainers. Check the included licenses before redistribution.

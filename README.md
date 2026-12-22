# Nexitfy

Nexitfy is an independently maintained Spotify customization toolkit derived from Spicetify CLI and Spicetify Marketplace.

## Repository status
This repository currently contains the project overview and GitHub Actions workflow definitions. The prepared CLI + Marketplace source tree is in the `Nexitfy-source-preview.zip` working artifact and still needs to be committed into this repository before CI can build it. Do not create a release yet.

## Planned layout
- `CLI/source/` — Go CLI source and bundled assets.
- `Marketplace/source/` — Marketplace custom-app source.
- `.github/workflows/` — Nexitfy CI and Windows release packaging workflows.

## Migration work prepared
- Nexitfy-owned CLI release/update endpoint references.
- Nexitfy-owned Marketplace release and resource URLs.
- `nexitfy` executable and independent default config paths.
- Windows release packaging workflow for the CLI and Marketplace.

Full Go and Marketplace builds have not yet passed. A release is not considered ready until source is committed, GitHub Actions succeeds, and a clean Windows installation/update test passes.

## Attribution and licenses
Nexitfy is derived from Spicetify CLI and Spicetify Marketplace. Original license files and notices are retained in each source directory. Nexitfy is not affiliated with Spotify or the upstream Spicetify maintainers. Check the included licenses before redistribution.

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
- [x] Freeze the Marketplace catalog captured on December 22, 2026.
- [x] Bundle repository manifests, current snippets, and the current blacklist into a local snapshot.
- [x] Remove runtime GitHub topic searches, runtime manifest downloads, and automatic Marketplace release checks.
- [x] Pin raw GitHub resource URLs to immutable commit SHAs where the manifest exposes a resolvable ref.
- [x] Configure manual and tag-triggered release publishing with SHA256SUMS for CLI and Marketplace archives.
- [ ] Publish the next checksummed release and test installation on a clean Windows machine.
- [ ] Review and pin or vendor the external code/style URLs listed in `Marketplace/source/resources/frozen-catalog.json` under `external_code_resources`; these are still served by third-party hosts and may change independently.
- [ ] Test the frozen Marketplace in a clean Spotify/Windows installation.

The frozen catalog currently contains 844 unique repositories and 1,099 manifests: 564 extension-topic repositories, 220 theme-topic repositories, and 66 app-topic repositories. It also contains 93 snippets and 35 blacklist entries. A repository can appear in more than one category.
The snapshot records 150 external executable/style URLs in `external_code_resources`. These remain hosted by their original publishers and may still change independently. Nexitfy does not rehost these third-party files without licence review.

New upstream topic entries will not appear automatically. A future Nexitfy source change can deliberately replace the snapshot. Third-party resources that could not be mapped to an immutable GitHub commit remain external and are listed explicitly in the snapshot.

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

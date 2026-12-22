# Source notes

This tree combines the two source archives supplied for Nexitfy. The CLI module/import path, release lookup/update URLs, CSS-map URL, installers, Marketplace resource URLs, release links, storage namespace, and visible product name were changed to Nexitfy. Existing third-party source notices and license files are retained.

The Marketplace still queries community repositories tagged for Spicetify compatibility; that is intentional so existing themes/extensions/apps remain discoverable. The embedded Spotify/Spicetify JavaScript API is also retained for compatibility with Spotify's customization runtime.

Local checks completed: Go files formatted with gofmt; shell installers pass `sh -n`; package JSON files parse. Full Go build and Marketplace type-check/build were not run here because the required Go 1.26 toolchain and pnpm dependencies are not available offline. GitHub Actions is configured to run those checks after source directories are committed.

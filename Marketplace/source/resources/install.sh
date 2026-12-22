#!/bin/sh

set -eu

releases_uri="https://github.com/Xslma19A/Nexitfy/releases"
if [ "$#" -gt 0 ]; then
    tag="$1"
else
    tag=$(curl --fail --silent --show-error --location -H 'Accept: application/vnd.github+json' "https://api.github.com/repos/Xslma19A/Nexitfy/releases?per_page=100" |
        sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"marketplace-v\([0-9.]*\)".*/\1/p' | head -n 1)
fi

tag=${tag#marketplace-v}
tag=${tag#v}
release_tag="marketplace-v$tag"
case "$tag" in
    ""|*[!0-9A-Za-z.+-]*)
        echo "Invalid or missing Nexitfy release tag: $tag" >&2
        exit 1
        ;;
esac

if command -v shasum >/dev/null 2>&1; then
    checksum_tool="shasum"
elif command -v sha256sum >/dev/null 2>&1; then
    checksum_tool="sha256sum"
else
    echo "shasum or sha256sum is required to verify Marketplace downloads." >&2
    exit 1
fi

echo "FETCHING Nexitfy Marketplace v$tag"

SPICETIFY_CONFIG_DIR="${SPICETIFY_CONFIG:-}"
if [ -z "$SPICETIFY_CONFIG_DIR" ]; then
    SPICETIFY_CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/Nexitfy"
fi
INSTALL_DIR="$SPICETIFY_CONFIG_DIR/CustomApps"
TARGET_DIR="$INSTALL_DIR/marketplace"
BACKUP_DIR="$INSTALL_DIR/marketplace.previous"
mkdir -p "$INSTALL_DIR"

tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/nexitfy-marketplace.XXXXXX")
cleanup() {
    rm -rf "$tmpdir"
}
trap cleanup EXIT HUP INT TERM

asset_name="nexitfy-marketplace-$tag.zip"
download_uri="$releases_uri/download/$release_tag/$asset_name"
checksum_uri="$releases_uri/download/$release_tag/SHA256SUMS"
archive="$tmpdir/$asset_name"
checksum_file="$tmpdir/SHA256SUMS"

echo "DOWNLOADING $download_uri"
curl --fail --location --silent --show-error --output "$archive" "$download_uri"
curl --fail --location --silent --show-error --output "$checksum_file" "$checksum_uri"

archive_size=$(wc -c < "$archive" | tr -d ' ')
[ "$archive_size" -le 104857600 ] || {
    echo "Marketplace archive exceeds the 100 MiB safety limit." >&2
    exit 1
}

expected_sum=$(awk -v file="$asset_name" '$2 == file || $2 == "*" file { print $1; exit }' "$checksum_file")
case "$expected_sum" in
    *[!0-9a-fA-F]*|"")
        echo "Missing or invalid SHA256 checksum for $asset_name." >&2
        exit 1
        ;;
esac
[ ${#expected_sum} -eq 64 ] || {
    echo "Invalid SHA256 checksum length for $asset_name." >&2
    exit 1
}

if [ "$checksum_tool" = "shasum" ]; then
    actual_sum=$(shasum -a 256 "$archive" | awk '{print $1}')
else
    actual_sum=$(sha256sum "$archive" | awk '{print $1}')
fi
if [ "$(printf '%s' "$actual_sum" | tr 'A-F' 'a-f')" != "$(printf '%s' "$expected_sum" | tr 'A-F' 'a-f')" ]; then
    echo "Marketplace ZIP checksum verification failed; existing files were not changed." >&2
    exit 1
fi

if unzip -Z1 "$archive" | grep -E '(^/|(^|/)\.\.(/|$))' >/dev/null; then
    echo "Marketplace archive contains an unsafe path; refusing to extract." >&2
    exit 1
fi
if zipinfo -l "$archive" | awk 'substr($1, 1, 1) == "l" { found = 1 } END { exit !found }'; then
    echo "Marketplace archive contains a symbolic link; refusing to extract." >&2
    exit 1
fi

staging="$tmpdir/extracted"
mkdir -p "$staging"
unzip -q -d "$staging" "$archive"
[ -f "$staging/marketplace-dist/index.js" ] || {
    echo "Marketplace archive is missing marketplace-dist/index.js." >&2
    exit 1
}

echo "INSTALLING verified Marketplace"
rm -rf "$BACKUP_DIR"
if [ -e "$TARGET_DIR" ]; then
    mv "$TARGET_DIR" "$BACKUP_DIR"
fi
if ! mv "$staging/marketplace-dist" "$TARGET_DIR"; then
    if [ -e "$BACKUP_DIR" ]; then
        mv "$BACKUP_DIR" "$TARGET_DIR"
    fi
    echo "Failed to replace Marketplace; previous installation restored." >&2
    exit 1
fi
rm -rf "$BACKUP_DIR"

# Remove the historical custom app alias if it exists.
nexitfy config custom_apps spicetify-nexitfy-marketplace-

nexitfy config inject_css 1
nexitfy config replace_colors 1

current_theme=$(nexitfy config current_theme)
if [ "${#current_theme}" -le 3 ]; then
    echo "No theme selected, using placeholder theme"
    THEME_DIR="$SPICETIFY_CONFIG_DIR/Themes/marketplace"
    mkdir -p "$THEME_DIR"
    if [ ! -f "$THEME_DIR/color.ini" ]; then
        curl --fail --location --silent --show-error \
            --output "$THEME_DIR/color.ini" \
            "https://raw.githubusercontent.com/Xslma19A/Nexitfy/main/Marketplace/source/resources/color.ini"
    fi
    nexitfy config current_theme marketplace
fi

if nexitfy config custom_apps marketplace; then
    echo "Added to config!"
    echo "APPLYING"
    nexitfy apply
else
    echo "Command failed"
    echo "Please run `nexitfy config custom_apps marketplace` manually"
    echo "Then run `nexitfy apply`"
    exit 1
fi

echo "Nexitfy Marketplace v$tag installed successfully."

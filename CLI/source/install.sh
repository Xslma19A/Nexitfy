#!/usr/bin/env sh
# Copyright 2022 khanhas.
# Copyright 2023-present Spicetify contributors.
# Edited from project Denoland install script (https://github.com/denoland/deno_install)

set -e

for arg in "$@"; do
    shift
    case "$arg" in
        "--root") override_root=1 ;;
        *)
        if echo "$arg" | grep -qv "^-"; then
            tag="$arg"
        else
            echo "Invalid option $arg" >&2
            exit 1
        fi
    esac
done

is_root() {
    [ "$(id -u)" -ne 0 ]
}

if ! is_root && [ "${override_root:-0}" -eq 0 ]; then
    echo "The script was ran under sudo or as root. The script will now exit"
    echo "If you hadn't intended to do this, please execute the script without root access to avoid problems with spicetify"
    echo "To override this behavior, pass the '--root' parameter to this script"
    exit
fi

spicetify_install="$HOME/.nexitfy"
exe="$spicetify_install/nexitfy"
installed_exe=
if [ -x "$exe" ]; then
    installed_exe="$exe"
elif command -v nexitfy >/dev/null 2>&1; then
    installed_exe=$(command -v nexitfy)
fi

if [ -n "$installed_exe" ]; then
    echo "Spicetify is already installed. Do you want to fix your installation? (Y/n)"
    read -r choice < /dev/tty
    if [ "$choice" != "N" ] && [ "$choice" != "n" ]; then
        "$installed_exe" update
        exit 0
    fi
fi

# wipe existing log
> install.log :

log() {
    echo "$1"
    echo "[$(date +'%H:%M:%S %Y-%m-%d')]" "$1" >> install.log
}

case $(uname -sm) in
    "Darwin x86_64") target="darwin-amd64" ;;
    "Darwin arm64") target="darwin-arm64" ;;
    "Linux x86_64") target="linux-amd64" ;;
    "Linux aarch64") target="linux-arm64" ;;
    *) log "Unsupported platform $(uname -sm). x86_64 and arm64 binaries for Linux and Darwin are available."; exit ;;
esac

# check for dependencies
command -v curl >/dev/null || { log "curl isn't installed!" >&2; exit 1; }
command -v tar >/dev/null || { log "tar isn't installed!" >&2; exit 1; }
command -v grep >/dev/null || { log "grep isn't installed!" >&2; exit 1; }
command -v awk >/dev/null || { log "awk isn't installed!" >&2; exit 1; }
if command -v shasum >/dev/null 2>&1; then
    checksum_tool="shasum"
elif command -v sha256sum >/dev/null 2>&1; then
    checksum_tool="sha256sum"
else
    log "shasum or sha256sum is required to verify release downloads" >&2
    exit 1
fi

# download uri
releases_uri=https://github.com/Xslma19A/Nexitfy/releases
if [ -z "$tag" ]; then
    tag=$(curl --fail --silent --show-error --location -H 'Accept: application/vnd.github+json' "https://api.github.com/repos/Xslma19A/Nexitfy/releases/latest" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
fi

tag=${tag#v}
case "$tag" in
    ""|*[!0-9A-Za-z.+-]*)
        log "Invalid or missing release tag: $tag" >&2
        exit 1
        ;;
esac

log "FETCHING Version $tag"

asset_name="nexitfy-$tag-$target.tar.gz"
download_uri="$releases_uri/download/v$tag/$asset_name"
checksum_uri="$releases_uri/download/v$tag/SHA256SUMS"

# locations
tar="$spicetify_install/nexitfy.tar.gz"
checksum_file="$spicetify_install/SHA256SUMS"

# installing
[ ! -d "$spicetify_install" ] && log "CREATING $spicetify_install" && mkdir -p "$spicetify_install"

log "DOWNLOADING $download_uri"
curl --fail --location --progress-bar --output "$tar" "$download_uri"
archive_size=$(wc -c < "$tar" | tr -d ' ')
[ "$archive_size" -le 104857600 ] || {
    rm -f "$tar"
    log "Nexitfy archive exceeds the 100 MiB safety limit" >&2
    exit 1
}
curl --fail --location --silent --show-error --output "$checksum_file" "$checksum_uri"

expected_sum=$(awk -v file="$asset_name" '$2 == file || $2 == "*" file { print $1; exit }' "$checksum_file")
case "$expected_sum" in
    *[!0-9a-fA-F]*|"")
        rm -f "$tar" "$checksum_file"
        log "Missing or invalid SHA256 checksum for $asset_name" >&2
        exit 1
        ;;
esac
[ ${#expected_sum} -eq 64 ] || {
    rm -f "$tar" "$checksum_file"
    log "Invalid SHA256 checksum length for $asset_name" >&2
    exit 1
}

if [ "$checksum_tool" = "shasum" ]; then
    actual_sum=$(shasum -a 256 "$tar" | awk '{print $1}')
else
    actual_sum=$(sha256sum "$tar" | awk '{print $1}')
fi
if [ "$(printf '%s' "$actual_sum" | tr 'A-F' 'a-f')" != "$(printf '%s' "$expected_sum" | tr 'A-F' 'a-f')" ]; then
    rm -f "$tar" "$checksum_file"
    log "SHA256 verification failed for $asset_name; archive was not extracted" >&2
    exit 1
fi

if tar -tzf "$tar" | grep -E '(^/|(^|/)\.\.(/|$))' >/dev/null; then
    rm -f "$tar" "$checksum_file"
    log "Archive contains an unsafe path; refusing to extract" >&2
    exit 1
fi
if tar -tvzf "$tar" | awk 'substr($1, 1, 1) != "-" && substr($1, 1, 1) != "d" { found = 1 } END { exit !found }'; then
    rm -f "$tar" "$checksum_file"
    log "Archive contains a link or special file; refusing to extract" >&2
    exit 1
fi

log "EXTRACTING verified archive"
tar xzf "$tar" -C "$spicetify_install"
rm -f "$checksum_file"

log "SETTING EXECUTABLE PERMISSIONS TO $exe"
chmod +x "$exe"

log "REMOVING $tar"
rm "$tar"

notfound() {
    cat << EOINFO
Manually add the directory to your \$PATH through your shell profile
export SPICETIFY_INSTALL="$spicetify_install"
export PATH="\$PATH:$spicetify_install"
EOINFO
}

endswith_newline() {
    [ "$(od -An -c "$1" | tail -1 | grep -o '.$')" = "\n" ]
}

check() {
    path="export PATH=\$PATH:$spicetify_install"
    shellrc=$HOME/$1

    if [ "$1" = ".zshrc" ] && [ -n "${ZDOTDIR}" ]; then
        shellrc=$ZDOTDIR/$1
    fi

    # Create shellrc if it doesn't exist
    if ! [ -f "$shellrc" ]; then
        log "CREATING $shellrc"
        touch "$shellrc"
    fi

    # Still checking again, in case touch command failed
    if [ -f "$shellrc" ]; then
        if ! grep -q "$spicetify_install" "$shellrc"; then
            log "APPENDING $spicetify_install to PATH in $shellrc"
            if ! endswith_newline "$shellrc"; then
                echo >> "$shellrc"
            fi
            echo "${2:-$path}" >> "$shellrc"
            export PATH="$spicetify_install:$PATH"
        else
            log "spicetify path already set in $shellrc, continuing..."
        fi
    else
        notfound
    fi
}

case $SHELL in
    *zsh) check ".zshrc" ;;
    *bash)
        [ -f "$HOME/.bashrc" ] && check ".bashrc"
        [ -f "$HOME/.bash_profile" ] && check ".bash_profile"
    ;;
    *fish) check ".config/fish/config.fish" "fish_add_path $spicetify_install" ;;
    *) notfound ;;
esac

case ":$PATH:" in
    *":$spicetify_install:"*) ;;
    *) export PATH="$spicetify_install:$PATH" ;;
esac

echo
log "Nexitfy v$tag was installed successfully to $spicetify_install"
if [ -n "${shellrc:-}" ] && [ -f "$shellrc" ]; then
    log "Open a new terminal or reload your shell profile to use spicetify:"
    log "  source \"$shellrc\""
    log "Then run 'nexitfy --help' to get started"
else
    log "After adding spicetify to your PATH, run 'nexitfy --help' to get started"
fi

echo "Do you want to install Nexitfy Marketplace? (Y/n)"
read -r choice < /dev/tty
if [ "$choice" = "N" ] || [ "$choice" = "n" ]; then
    echo "Nexitfy Marketplace installation aborted"
    exit 0
fi
echo "Downloading the Nexitfy Marketplace installer..."
marketplace_installer=$(mktemp "${TMPDIR:-/tmp}/nexitfy-marketplace-install.XXXXXX")
if curl --fail --location --silent --show-error \
    --output "$marketplace_installer" \
    "https://raw.githubusercontent.com/Xslma19A/Nexitfy/main/Marketplace/source/resources/install.sh"; then
    if sh "$marketplace_installer"; then
        rm -f "$marketplace_installer"
    else
        status=$?
        rm -f "$marketplace_installer"
        exit "$status"
    fi
else
    rm -f "$marketplace_installer"
    echo "Failed to download the Marketplace installer." >&2
    exit 1
fi

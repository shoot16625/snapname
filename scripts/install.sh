#!/bin/bash
# Installs snapname from the latest GitHub release:
#   curl -fsSL https://raw.githubusercontent.com/shoot16625/snapname/main/scripts/install.sh | bash
#
# Puts Snapname.app in /Applications (or ~/Applications when that is not writable) and links the
# snapname command into /usr/local/bin (or ~/.local/bin). Never asks for sudo.
#
#   SNAPNAME_VERSION=0.1.0   install that release instead of the latest
#   SNAPNAME_DOWNLOAD_URL=…  install from that zip (for testing a build)
#   bash install.sh --uninstall
set -euo pipefail

REPO="shoot16625/snapname"
BUNDLE_ID="party.yoriai.snapname.direct"

say() { echo "snapname: $*"; }
die() { echo "snapname: error: $*" >&2; exit 1; }

[[ "$(uname -s)" == "Darwin" ]] || die "snapname runs on macOS only"
[[ "$(uname -m)" == "arm64" ]] || die "snapname needs a Mac with Apple silicon"
major="$(sw_vers -productVersion | cut -d. -f1)"
(( major >= 26 )) || die "snapname needs macOS 26 or later (this Mac has $(sw_vers -productVersion))"

pick_app_dir() {
    if [[ -w /Applications ]]; then echo /Applications; else mkdir -p "$HOME/Applications"; echo "$HOME/Applications"; fi
}

pick_bin_dir() {
    if [[ -d /usr/local/bin && -w /usr/local/bin ]]; then echo /usr/local/bin; else mkdir -p "$HOME/.local/bin"; echo "$HOME/.local/bin"; fi
}

quit_running_app() {
    if pgrep -xq Snapname; then
        say "quitting the running Snapname"
        osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
        for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -xq Snapname || break; sleep 0.5; done
    fi
}

uninstall() {
    quit_running_app
    local removed=0
    for app in /Applications/Snapname.app "$HOME/Applications/Snapname.app"; do
        if [[ -d "$app" ]] && [[ "$(defaults read "$app/Contents/Info" CFBundleIdentifier 2>/dev/null)" == "$BUNDLE_ID" ]]; then
            rm -rf "$app"; say "removed $app"; removed=1
        fi
    done
    for link in /usr/local/bin/snapname "$HOME/.local/bin/snapname"; do
        if [[ -L "$link" && "$(readlink "$link")" == */Snapname.app/Contents/Helpers/snapname ]]; then
            rm -f "$link"; say "removed $link"; removed=1
        fi
    done
    [[ $removed == 1 ]] || say "nothing to remove"
    say "settings are kept in ~/Library/Containers/$BUNDLE_ID and ~/Library/Group Containers/"
}

if [[ "${1:-}" == "--uninstall" ]]; then uninstall; exit 0; fi

if [[ -n "${SNAPNAME_DOWNLOAD_URL:-}" ]]; then
    url="$SNAPNAME_DOWNLOAD_URL"
elif [[ -n "${SNAPNAME_VERSION:-}" ]]; then
    url="https://github.com/$REPO/releases/download/v${SNAPNAME_VERSION#v}/Snapname.zip"
else
    url="https://github.com/$REPO/releases/latest/download/Snapname.zip"
fi

tmp="$(mktemp -d)"
trap 'rm -rf "${tmp:?}"' EXIT

say "downloading $url"
curl -fL --progress-bar -o "$tmp/Snapname.zip" "$url" || die "download failed"
ditto -x -k "$tmp/Snapname.zip" "$tmp/unpacked"
new_app="$tmp/unpacked/Snapname.app"
[[ -d "$new_app" ]] || die "the download has no Snapname.app"

# Only a signed and notarized app gets installed.
codesign --verify --deep --strict "$new_app" 2>/dev/null || die "the app's signature is not valid"
spctl --assess --type execute "$new_app" 2>/dev/null || die "macOS does not accept the app (not notarized?)"

quit_running_app
app_dir="$(pick_app_dir)"
rm -rf "${app_dir:?}/Snapname.app"
ditto "$new_app" "$app_dir/Snapname.app"
say "installed $app_dir/Snapname.app ($(defaults read "$app_dir/Snapname.app/Contents/Info" CFBundleShortVersionString))"

bin_dir="$(pick_bin_dir)"
ln -sf "$app_dir/Snapname.app/Contents/Helpers/snapname" "$bin_dir/snapname"
say "linked $bin_dir/snapname"
case ":$PATH:" in
    *":$bin_dir:"*) ;;
    *) say "add $bin_dir to PATH to use the snapname command, e.g.: echo 'export PATH=\"$bin_dir:\$PATH\"' >> ~/.zshrc" ;;
esac

open "$app_dir/Snapname.app"
say "done. snapname is in the menu bar."

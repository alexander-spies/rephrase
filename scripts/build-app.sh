#!/bin/bash
# Builds build/Rephrase.app and signs it. With --install it also installs the app to ~/Applications and launches it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
BUNDLE_ID="com.alexanderspies.rephrase"
IDENTITY="${REPHRASE_SIGN_IDENTITY:-Rephrase Local Signing}"
APP="$ROOT/build/Rephrase.app"

INSTALL=0
for arg in "$@"; do
    case "$arg" in
        --install) INSTALL=1 ;;
        *) echo "Unknown argument: $arg (allowed: --install)" >&2; exit 2 ;;
    esac
done

swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Rephrase" "$APP/Contents/MacOS/Rephrase"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT"/Resources/MenuBar-*.svg "$APP/Contents/Resources/"

# App icon: every size iconutil expects, scaled down from the 1024 px master.
ICONSET="$ROOT/build/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$ROOT/Resources/AppIcon.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) "$ROOT/Resources/AppIcon.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

# No -v: a self-signed certificate counts as untrusted and is missing from the "valid only" list.
if security find-identity -p codesigning | grep -F "\"$IDENTITY\"" >/dev/null; then
    codesign --force --options runtime --sign "$IDENTITY" "$APP"
    echo "Signed with \"$IDENTITY\"."
else
    codesign --force --options runtime --sign - "$APP"
    echo "" >&2
    echo "!!! WARNING: identity \"$IDENTITY\" not found, signed ad hoc." >&2
    echo "!!! Accessibility permission has to be granted again after every build, see README" >&2
    echo "" >&2
fi

echo "Built: $APP"

if [ "$INSTALL" -eq 1 ]; then
    DEST="$HOME/Applications/Rephrase.app"
    osascript -e "quit app id \"$BUNDLE_ID\"" >/dev/null 2>&1 || true
    mkdir -p "$HOME/Applications"
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    open "$DEST"
    echo "Installed and launched: $DEST"
fi

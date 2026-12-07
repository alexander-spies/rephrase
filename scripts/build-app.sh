#!/bin/bash
# Builds build/Rephrase.app and signs it. With --install it also installs the app to ~/Applications and launches it.
# With --release it builds for Apple silicon and Intel, insists on the fixed signing identity and zips the app
# to build/Rephrase.zip for a GitHub release.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
BUNDLE_ID="com.alexanderspies.rephrase"
IDENTITY="${REPHRASE_SIGN_IDENTITY:-Rephrase Local Signing}"
APP="$ROOT/build/Rephrase.app"

INSTALL=0
RELEASE=0
for arg in "$@"; do
    case "$arg" in
        --install) INSTALL=1 ;;
        --release) RELEASE=1 ;;
        *) echo "Unknown argument: $arg (allowed: --install, --release)" >&2; exit 2 ;;
    esac
done

BUILD_FLAGS=(-c release)
if [ "$RELEASE" -eq 1 ]; then
    BUILD_FLAGS+=(--arch arm64 --arch x86_64)
fi
swift build "${BUILD_FLAGS[@]}"
BIN_DIR="$(swift build "${BUILD_FLAGS[@]}" --show-bin-path)"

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
elif [ "$RELEASE" -eq 1 ]; then
    # Users' Accessibility permission is tied to the signing certificate. An ad hoc release would
    # lose it with every update, so a release is never signed ad hoc.
    echo "Identity \"$IDENTITY\" not found. A release must be signed with it, see README." >&2
    exit 1
else
    codesign --force --options runtime --sign - "$APP"
    echo "" >&2
    echo "!!! WARNING: identity \"$IDENTITY\" not found, signed ad hoc." >&2
    echo "!!! Accessibility permission has to be granted again after every build, see README" >&2
    echo "" >&2
fi

echo "Built: $APP"

if [ "$RELEASE" -eq 1 ]; then
    codesign --verify --strict "$APP"
    ZIP="$ROOT/build/Rephrase.zip"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
    echo "Zipped: $ZIP"
    shasum -a 256 "$ZIP"
fi

if [ "$INSTALL" -eq 1 ]; then
    DEST="$HOME/Applications/Rephrase.app"
    osascript -e "quit app id \"$BUNDLE_ID\"" >/dev/null 2>&1 || true
    mkdir -p "$HOME/Applications"
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    open "$DEST"
    echo "Installed and launched: $DEST"
fi

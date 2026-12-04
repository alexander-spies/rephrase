#!/bin/bash
# Baut build/Rephrase.app und signiert sie. Mit --install wird sie nach ~/Applications installiert und gestartet.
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
        *) echo "Unbekanntes Argument: $arg (erlaubt: --install)" >&2; exit 2 ;;
    esac
done

swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN_DIR/Rephrase" "$APP/Contents/MacOS/Rephrase"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

# Ohne -v: ein selbst signiertes Zertifikat gilt als nicht vertrauenswürdig und fehlt in der "valid only"-Liste.
if security find-identity -p codesigning | grep -F "\"$IDENTITY\"" >/dev/null; then
    codesign --force --options runtime --sign "$IDENTITY" "$APP"
    echo "Signiert mit \"$IDENTITY\"."
else
    codesign --force --options runtime --sign - "$APP"
    echo "" >&2
    echo "!!! WARNUNG: Identität \"$IDENTITY\" nicht gefunden, ad hoc signiert." >&2
    echo "!!! Berechtigung ‚Bedienungshilfen‘ muss nach jedem Build neu erteilt werden, siehe README" >&2
    echo "" >&2
fi

echo "Gebaut: $APP"

if [ "$INSTALL" -eq 1 ]; then
    DEST="$HOME/Applications/Rephrase.app"
    osascript -e "quit app id \"$BUNDLE_ID\"" >/dev/null 2>&1 || true
    mkdir -p "$HOME/Applications"
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    open "$DEST"
    echo "Installiert und gestartet: $DEST"
fi

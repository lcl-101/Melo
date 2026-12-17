#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

CONFIG="release"
CREATE_DMG=false

for arg in "$@"; do
    case "$arg" in
        --debug)
            CONFIG="debug"
            ;;
        --dmg)
            CREATE_DMG=true
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

echo "==> Building Melo ($CONFIG)..."
swift build --disable-sandbox -c "$CONFIG"

BIN_PATH="$(swift build --disable-sandbox -c "$CONFIG" --show-bin-path)/Melo"
APP_DIR="$ROOT_DIR/dist/Melo.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/Melo"
chmod +x "$MACOS_DIR/Melo"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"

ICNS_SRC="$ROOT_DIR/Resources/AppIcon.icns"
if [[ ! -f "$ICNS_SRC" ]]; then
    echo "==> Generating AppIcon.icns..."
    if [[ -f "$ROOT_DIR/Resources/AppIconSource.png" ]]; then
        swift "$ROOT_DIR/scripts/generate-icns.swift" \
            "$ROOT_DIR/Resources/AppIconSource.png" \
            "$ROOT_DIR/Resources/AppIcon.png" \
            "$ICNS_SRC"
    else
        swift "$ROOT_DIR/scripts/generate-icns.swift" \
            "$ROOT_DIR/Resources/AppIcon.png" \
            "$ICNS_SRC"
    fi
fi

cp "$ICNS_SRC" "$RESOURCES_DIR/AppIcon.icns"

echo "==> Ad-hoc code signing..."
codesign --force --deep --sign - "$APP_DIR"
touch "$APP_DIR"

echo "==> Built app bundle at: $APP_DIR"

if [[ "$CREATE_DMG" == "true" ]]; then
    DMG_PATH="$ROOT_DIR/dist/Melo-1.0.0.dmg"
    DMG_STAGE="$(mktemp -d)"
    trap 'rm -rf "$DMG_STAGE"' EXIT

    cp -R "$APP_DIR" "$DMG_STAGE/Melo.app"
    ln -s /Applications "$DMG_STAGE/Applications"

    echo "==> Creating DMG installer at: $DMG_PATH..."
    rm -f "$DMG_PATH"
    hdiutil create \
        -volname "Melo" \
        -srcfolder "$DMG_STAGE" \
        -ov \
        -format UDZO \
        "$DMG_PATH"
    echo "==> Built DMG installer at: $DMG_PATH"
fi

echo "    Launch with: open \"$APP_DIR\""

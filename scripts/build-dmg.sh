#!/bin/bash
#
# Builds a Release .app and packages it into a distributable DMG.
#
#   ./scripts/build-dmg.sh [output.dmg]
#
# Defaults to dist/Bublex Wall <version>.dmg, where <version> is read
# from the project's MARKETING_VERSION so the filename can't drift from the build.
#
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_DIR="$REPO_ROOT/BublexWall"
PROJECT="$PROJECT_DIR/BublexWall.xcodeproj"
SCHEME="BublexWall"
VOLUME_NAME="Bublex Wall"
APP_NAME="Bublex Wall.app"

# Dedicated derived data path so the packaged binary is always the one this run
# produced, never a stale artifact from an Xcode session.
BUILD_DIR="$(mktemp -d)"
trap 'rm -rf "$BUILD_DIR"' EXIT

echo "==> Building Release…"
xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
    -destination 'platform=macOS' -derivedDataPath "$BUILD_DIR/dd" \
    clean build >"$BUILD_DIR/build.log" 2>&1 || {
        echo "Build failed. Last 40 lines:" >&2
        tail -40 "$BUILD_DIR/build.log" >&2
        exit 1
    }

APP_PATH="$BUILD_DIR/dd/Build/Products/Release/$APP_NAME"
[ -d "$APP_PATH" ] || { echo "Built app not found at $APP_PATH" >&2; exit 1; }

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP_PATH/Contents/Info.plist")
OUTPUT_DMG="${1:-$REPO_ROOT/dist/$VOLUME_NAME $VERSION.dmg}"
mkdir -p "$(dirname "$OUTPUT_DMG")"

echo "==> Verifying build…"
# Guard the two things that have silently regressed before: a non-arm64 slice, and
# the get-task-allow debug entitlement leaking into a build we hand to other people
# (it lets any process attach a debugger and read the Keychain password from memory).
lipo -info "$APP_PATH/Contents/MacOS/Bublex Wall" | grep -q "architecture: arm64" \
    || { echo "Expected an arm64-only binary" >&2; exit 1; }
if codesign -d --entitlements - "$APP_PATH" 2>&1 | grep -q "get-task-allow"; then
    echo "Refusing to package: Release build contains get-task-allow" >&2
    exit 1
fi
echo "    arm64 ✓   no debug entitlement ✓   version $VERSION"

echo "==> Staging…"
STAGING="$BUILD_DIR/staging"
mkdir -p "$STAGING"
cp -R "$APP_PATH" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

TEMP_DMG="$BUILD_DIR/temp.dmg"
hdiutil create -volname "$VOLUME_NAME" -srcfolder "$STAGING" -ov -format UDRW \
    -size 64m "$TEMP_DMG" >/dev/null

# Mount at the default /Volumes/<name> location — Finder only exposes a volume as a
# scriptable `disk` object when it's mounted there, not at a custom -mountpoint.
hdiutil attach "$TEMP_DMG" -noautoopen >/dev/null
MOUNT_DIR="/Volumes/$VOLUME_NAME"
trap 'hdiutil detach "$MOUNT_DIR" -force >/dev/null 2>&1 || true; rm -rf "$BUILD_DIR"' EXIT
sleep 2

echo "==> Arranging window…"
# Deliberately no background image: that needs a .background folder on the volume,
# which shows up as a visible stray folder for anyone who has Finder's "show hidden
# files" turned on. A plain two-icon layout looks correct for everyone.
osascript <<OSA >/dev/null
tell application "Finder"
    tell disk "$VOLUME_NAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 150, 760, 470}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 128
        set text size of viewOptions to 13
        set position of item "$APP_NAME" of container window to {150, 140}
        set position of item "Applications" of container window to {410, 140}
        close
        open
        update without registering applications
        delay 1
    end tell
end tell
OSA

# The kernel creates .fseventsd as soon as the volume mounts read-write; it would be
# baked into the final image at convert time like any other file.
rm -rf "$MOUNT_DIR/.fseventsd" 2>/dev/null || true

sync
hdiutil detach "$MOUNT_DIR" >/dev/null
trap 'rm -rf "$BUILD_DIR"' EXIT

echo "==> Compressing…"
rm -f "$OUTPUT_DMG"
hdiutil convert "$TEMP_DMG" -format UDZO -imagekey zlib-level=9 -o "$OUTPUT_DMG" >/dev/null

echo "==> Done: $OUTPUT_DMG ($(du -h "$OUTPUT_DMG" | cut -f1))"

#!/bin/bash
# Refresh the Finder-authored DMG template locally. Release builds reuse it without Finder.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' Sources/FeishuShot/App/Info.plist)"
APP="${1:-dist/$APP_NAME.app}"
APP_BUNDLE="$APP_NAME.app"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/feishushot-dmg-template.XXXXXX")"
MOUNT="$WORK/volume"
MOUNTED=0
cleanup() {
  if [ "$MOUNTED" = 1 ]; then hdiutil detach "$MOUNT" >/dev/null || return; fi
  rm -rf "$WORK"
}
trap cleanup EXIT

swift scripts/make_dmg_background.swift "$WORK" "$APP_NAME"
tiffutil -cathidpicheck "$WORK/installer.tiff" "$WORK/installer@2x.tiff" -out "$WORK/background.tiff"
hdiutil create -size 64m -fs HFS+ -layout NONE -volname "$APP_NAME" "$WORK/template.dmg" >/dev/null
hdiutil attach -noautoopen -mountpoint "$MOUNT" "$WORK/template.dmg" >/dev/null
MOUNTED=1
mkdir "$MOUNT/.background"
cp "$WORK/background.tiff" "$MOUNT/.background/background.tiff"
ditto "$APP" "$MOUNT/$APP_BUNDLE"
ln -s /Applications "$MOUNT/Applications"

/usr/bin/osascript - "$MOUNT" "$APP_BUNDLE" <<'APPLESCRIPT'
on run {mountPath, appBundle}
    set volumeFolder to POSIX file mountPath as alias
    tell application "Finder"
        set volumeItem to folder volumeFolder
        tell volumeItem
            open
            delay 1
            tell container window
                set current view to icon view
                set toolbar visible to false
                set statusbar visible to false
                set bounds to {200, 145, 840, 567}
            end tell
            set viewOptions to icon view options of container window
            set arrangement of viewOptions to not arranged
            set icon size of viewOptions to 96
            set text size of viewOptions to 13
            set background picture of viewOptions to file ".background:background.tiff"
            set position of item appBundle to {175, 190}
            set position of item "Applications" to {465, 190}
            delay 1
            close
        end tell
    end tell
end run
APPLESCRIPT

test -s "$MOUNT/.DS_Store"
# Keep the bundle directory and its Finder position without retaining an application binary.
rm -rf "$MOUNT/$APP_BUNDLE/Contents"
if [ "$(uname -m)" = arm64 ]; then
  bless --folder "$MOUNT"
else
  bless --folder "$MOUNT" --openfolder "$MOUNT"
fi
hdiutil detach "$MOUNT" >/dev/null
MOUNTED=0
hdiutil convert "$WORK/template.dmg" -format UDZO -ov -o Resources/InstallerTemplate.dmg >/dev/null

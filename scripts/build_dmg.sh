#!/bin/bash
# Fill the Finder-authored volume offline. Keeping its filesystem preserves the background bookmark.
set -euo pipefail
APP="${1:?usage: build_dmg.sh <app-bundle> <output.dmg>}"
DEST="${2:?usage: build_dmg.sh <app-bundle> <output.dmg>}"
TEMPLATE="$(cd "$(dirname "$0")/.." && pwd)/Resources/InstallerTemplate.dmg"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/feishushot-dmg-build.XXXXXX")"
MOUNT="$WORK/volume"
MOUNTED=0

cleanup() {
  if [ "$MOUNTED" = 1 ]; then hdiutil detach "$MOUNT" >/dev/null || return; fi
  rm -rf "$WORK"
}
trap cleanup EXIT

hdiutil convert "$TEMPLATE" -format UDRW -o "$WORK/writable.dmg" >/dev/null
APP_KIB="$(du -sk "$APP" | cut -f1)"
if [ "$APP_KIB" -gt 32768 ]; then
  hdiutil resize -size "$((APP_KIB + 32768))k" "$WORK/writable.dmg" >/dev/null
fi
hdiutil attach -nobrowse -noautoopen -mountpoint "$MOUNT" "$WORK/writable.dmg" >/dev/null
MOUNTED=1
APP_DEST="$MOUNT/$(basename "$APP")"
if [ ! -d "$APP_DEST" ]; then
  echo "Installer template must contain $(basename "$APP"); run scripts/make_dmg_template.sh." >&2
  exit 1
fi
ditto "$APP" "$APP_DEST"
hdiutil detach "$MOUNT" >/dev/null
MOUNTED=0

hdiutil convert "$WORK/writable.dmg" -format UDZO -o "$WORK/finished.dmg" >/dev/null
mv -f "$WORK/finished.dmg" "$DEST"

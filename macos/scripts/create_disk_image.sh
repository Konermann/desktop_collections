#!/bin/sh
# Puts the app into a disk image whose window shows where to drag it.
#
#   sh macos/scripts/create_disk_image.sh <app> <disk image>
#
# macos/scripts/generate_screenshots.sh draws the picture in the window. No window opens for this, and the volume stays
# invisible in the Finder.
set -eu

MACOS_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
if [ "$#" -ne 2 ]; then
  echo "usage: $0 <app> <disk image>" >&2
  exit 64
fi
app="$1"
image="$2"
pictures="$MACOS_DIR/Resources/DiskImage"

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/desktop-collections-image.XXXXXX")"
volume="$WORK_DIR/volume"
draft="$WORK_DIR/draft.dmg"

# Other programs may look at a new volume for a moment, for example the virus scanner of macOS.
detach() {
  for pause in 1 2 4 8; do
    /usr/bin/hdiutil detach -quiet "$volume" && return
    sleep "$pause"
  done
  /usr/bin/hdiutil detach -quiet -force "$volume"
}

cleanup() {
  if [ -d "$volume/.background" ]; then
    detach || true
  fi
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT HUP INT TERM

megabytes=$(($(du -sm "$app" | cut -f 1) + 20))
/usr/bin/hdiutil create -quiet -size "${megabytes}m" -fs HFS+ -volname "Desktop Collections" "$draft"
/usr/bin/hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$volume" "$draft"

mkdir "$volume/.background"
/usr/bin/tiffutil -cathidpicheck "$pictures/window.png" "$pictures/window-retina.png" \
  -out "$volume/.background/window.tiff" 2>/dev/null
/usr/bin/ditto "$app" "$volume/Desktop Collections.app"
ln -s /Applications "$volume/Applications"
cp "$MACOS_DIR/Resources/DesktopCollections.icns" "$volume/.VolumeIcon.icns"
# The mark that this volume has its own icon.
/usr/bin/xattr -wx com.apple.FinderInfo \
  0000000000000000040000000000000000000000000000000000000000000000 "$volume"
python3 "$MACOS_DIR/scripts/disk_image_layout.py" "$volume"

detach
rm -f "$image"
/usr/bin/hdiutil convert -quiet -format ULMO -o "$image" "$draft"
/usr/bin/hdiutil verify -quiet "$image"

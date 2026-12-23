#!/bin/sh
# Takes the pictures in linux/docs/previews again. preview_story.py says what they show.
#
#   sh linux/scripts/capture_previews.sh
#
# Uses a private desktop, so nothing from this computer gets into the pictures. Needs KDE Plasma 6 with
# Spectacle, and the program from linux/rebuild.sh or package_release.sh. Takes about 15 seconds.
set -eu

scripts=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
new=$(mktemp -d)
trap 'rm -rf "$new"' EXIT
for theme in dark light; do
  python3 "$scripts/preview_story.py" "$new" "$theme"
done
mv "$new"/*.png "$scripts/../docs/previews/"

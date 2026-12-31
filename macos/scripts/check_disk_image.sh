#!/bin/sh
# Uses the disk image like somebody who has just downloaded it, and takes a picture of each step.
#
#   sh macos/scripts/check_disk_image.sh <disk image> <picture folder>
#
# It presses keys and replaces the app in Applications, so it only runs on the Macs of GitHub.
set -eu

if [ "${GITHUB_ACTIONS:-}" != true ]; then
  echo "error: this replaces the app in Applications, so it only runs on the Macs of GitHub." >&2
  exit 1
fi
image="$1"
pictures="$2"
name="Desktop Collections"
volume="/Volumes/$name"
new="$volume/$name.app"
installed="/Applications/$name.app"
mkdir -p "$pictures"

finder() {
  osascript -e "tell application \"Finder\" to $1"
}

# Asks about the windows of the app, or presses keys.
events() {
  osascript -e "tell application \"System Events\" to $1"
}

# Moves the mouse like a person: from one place on the screen to another, with the button held.
drag() {
  osascript -l JavaScript - "$@" <<'SCRIPT'
ObjC.import('CoreGraphics')
function run(places) {
  const [x, y, toX, toY] = places.map(Number)
  const post = (type, part, pause) => {
    const point = $.CGPointMake(x + (toX - x) * part, y + (toY - y) * part)
    $.CGEventPost($.kCGHIDEventTap, $.CGEventCreateMouseEvent($(), type, point, $.kCGMouseButtonLeft))
    delay(pause)
  }
  post($.kCGEventMouseMoved, 0, 0.3)
  post($.kCGEventLeftMouseDown, 0, 0.3)
  for (let step = 1; step <= 30; step += 1) {
    post($.kCGEventLeftMouseDragged, step / 30, 0.02)
  }
  post($.kCGEventLeftMouseDragged, 1, 0.5)
  post($.kCGEventLeftMouseUp, 1, 0)
}
SCRIPT
}

wait_for() {
  what=$1
  shift
  for _ in $(seq 100); do
    if "$@" > /dev/null 2>&1; then
      return
    fi
    sleep 0.2
  done
  screencapture -x "$pictures/problem.png"
  echo "error: waited too long for $what" >&2
  exit 1
}

# The Finder counts from the top left corner, without the title bar.
has_window() {
  [ "$(finder "get bounds of window \"$name\"")" = "240, 168, 900, 608" ]
}

has_welcome_window() {
  events "get name of windows of (processes whose name is \"$name\")" | grep -q "Welcome to $name"
}

has_button() {
  events "get name of buttons of windows of (processes whose name is \"$name\")" | tr ',' '\n' | grep -qx " *$1"
}

runs() {
  pgrep -f "^$1/Contents/MacOS/"
}

runs_only() {
  runs "$1" && ! runs "$2"
}

version() {
  /usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$1/Contents/Info.plist"
}

# Starts the app from the disk image like a double-click, and agrees to its question.
agree() {
  finder "open (POSIX file \"$new\" as alias)" > /dev/null
  wait_for "the question" has_button "$1"
  sleep 1
  screencapture -x "$pictures/$2.png"
  events "key code 36"
  wait_for "the app in Applications" runs_only "$installed" "$new"
  wait_for "its window" has_welcome_window
  if [ "$(version "$installed")" != "$(version "$new")" ]; then
    echo "error: Applications has version $(version "$installed")." >&2
    exit 1
  fi
}

echo "==> Open the disk image"
rm -rf "$installed"
open "$image"
wait_for "the window of the disk image" has_window
sleep 2
screencapture -x "$pictures/window.png"

echo "==> Drag the app into Applications"
drag 416 396 724 396
wait_for "the whole app in Applications" codesign --verify --strict "$installed"
rm -rf "$installed"

echo "==> Open the app on the disk image, which moves it"
agree "Move to Applications" move

echo "==> Update an older version that runs"
pkill -f "^$installed/Contents/MacOS/"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString 0.0.1" "$installed/Contents/Info.plist"
codesign --force --sign - "$installed" 2> /dev/null
open "$installed"
wait_for "the window of the older version" has_welcome_window
agree Update update

echo "The disk image works."

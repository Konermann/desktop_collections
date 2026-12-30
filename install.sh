#!/bin/sh
# Installs or updates Desktop Collections on macOS and Linux, for the current user and without sudo.
#
#   curl -fsSL https://raw.githubusercontent.com/Konermann/desktop_collections/main/install.sh | sh
#
# Options, written after `sh -s --` when the script comes from curl:
#   --version 1.2.3   install this version instead of the newest one
#   --from-source     build and install the checkout that contains this script
#
# DESKTOP_COLLECTIONS_INSTALL_DIR changes the folder for the macOS app. The default is /Applications,
# or ~/Applications if your account cannot write there.
set -eu

repository="Konermann/desktop_collections"
app="Desktop Collections.app"

fail() {
  echo "Not installed: $*" >&2
  exit 1
}

fetch() { # url, file
  curl --proto '=https' --tlsv1.2 -fsSL --retry 2 -o "$2" "$1"
}

# The list contains both platforms and test versions such as macos-v1.2.0-rc.1, which do not match.
newest_version() { # platform
  fetch "https://api.github.com/repos/$repository/releases?per_page=100" "$work/releases" ||
    fail "GitHub did not return the list of versions. Try again later."
  tr ',' '\n' < "$work/releases" |
    sed -n "s/.*\"tag_name\": *\"$1-v\([0-9]*\.[0-9]*\.[0-9]*\)\".*/\1/p" |
    sort -t . -k 1,1n -k 2,2n -k 3,3n | tail -n 1
}

download() { # platform, version, file
  address="https://github.com/$repository/releases/download/$1-v$2"
  echo "Downloading Desktop Collections $2..."
  if ! fetch "$address/$3" "$work/$3" || ! fetch "$address/$3.sha256" "$work/$3.sha256"; then
    fail "version $2 could not be downloaded from https://github.com/$repository/releases"
  fi
  expected=$(cut -d ' ' -f 1 < "$work/$3.sha256")
  if command -v sha256sum > /dev/null; then
    actual=$(sha256sum "$work/$3")
  else
    actual=$(shasum -a 256 "$work/$3")
  fi
  [ "$expected" = "${actual%% *}" ] || fail "the download does not match its checksum."
}

install_macos() {
  [ "$(sysctl -n hw.optional.arm64 2> /dev/null)" = 1 ] || fail "the app needs a Mac with Apple silicon."
  [ "$(sw_vers -productVersion | cut -d . -f 1)" -ge 13 ] || fail "the app needs macOS 13 or newer."
  if [ -d /opt/homebrew/Caskroom/desktop-collections ]; then
    fail "Homebrew manages the app. Update it with: brew upgrade --cask desktop-collections"
  fi

  if [ "$from_source" = 1 ]; then
    sh "$checkout/macos/build.sh"
    new="${DESKTOP_COLLECTIONS_BUILD_DIR:-$checkout/macos/build}/$app"
  else
    version=${version:-$(newest_version macos)}
    [ -n "$version" ] || fail "there is no macOS release yet."
    archive="Desktop-Collections-macos-$version-arm64.zip"
    download macos "$version" "$archive"
    ditto -x -k "$work/$archive" "$work"
    new="$work/$app"
  fi
  codesign --verify --deep --strict "$new" || fail "the app is damaged."

  folder="${DESKTOP_COLLECTIONS_INSTALL_DIR:-/Applications}"
  if [ -z "${DESKTOP_COLLECTIONS_INSTALL_DIR:-}" ] &&
    { [ ! -w /Applications ] || [ -d "$HOME/Applications/$app" ]; }; then
    folder="$HOME/Applications"
  fi
  mkdir -p "$folder"

  # The new app is complete before the old one goes, and the old one comes back if the swap fails.
  staging=$(mktemp -d "$folder/.desktop-collections.XXXXXX")
  ditto "$new" "$staging/$app"
  stop_app
  # Whoever stopped the installer now would lose both.
  trap '' HUP INT TERM
  if [ -e "$folder/$app" ]; then
    mv "$folder/$app" "$staging/old"
  fi
  if ! mv "$staging/$app" "$folder/$app"; then
    [ ! -e "$staging/old" ] || mv "$staging/old" "$folder/$app"
    fail "$folder/$app could not be replaced."
  fi
  trap 'exit 1' HUP INT TERM
  rm -rf "$staging"
  staging=""

  echo "Installed Desktop Collections in $folder. Look for its icon in the menu bar."
  # macOS can take a moment to notice that the old app has ended. Without -n, it would look for that one and fail.
  open -n "$folder/$app"
}

stop_app() {
  # After an update from within the app, options follow the name.
  running="/$app/Contents/MacOS/Desktop Collections( |\$)"
  pkill -U "$(id -u)" -f "$running" || return 0
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    pgrep -U "$(id -u)" -f "$running" > /dev/null || return 0
    sleep 0.25
  done
  fail "Desktop Collections is still running. Quit it and try again."
}

install_linux() {
  command -v python3 > /dev/null || fail "the installer needs Python 3."
  if [ "$from_source" = 1 ]; then
    bash "$checkout/linux/rebuild.sh"
    return
  fi
  [ "$(uname -m)" = x86_64 ] || fail "releases are only made for x86-64 processors. On others, build the app from source."
  # Without a desktop, for example over SSH, these are empty, and nobody can tell.
  case "${XDG_CURRENT_DESKTOP:-KDE}" in
    *KDE*) ;;
    *) fail "the app needs KDE Plasma 6, and this desktop is $XDG_CURRENT_DESKTOP." ;;
  esac
  [ "${KDE_SESSION_VERSION:-6}" -ge 6 ] || fail "the app needs KDE Plasma 6 or newer."
  [ "${XDG_SESSION_TYPE:-wayland}" != x11 ] || fail "the app needs Wayland. Choose it when you log in."
  version=${version:-$(newest_version linux)}
  [ -n "$version" ] || fail "there is no Linux release yet."
  name="desktop-collections-linux-$version-$(uname -m)"
  download linux "$version" "$name.tar.gz"
  tar -xzf "$work/$name.tar.gz" -C "$work"
  bash "$work/$name/install.sh" --settings
}

main() {
  version=""
  from_source=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --version)
        [ $# -ge 2 ] || fail "--version needs a number such as 1.2.3."
        version="${2#v}"
        shift
        ;;
      --from-source)
        from_source=1
        checkout=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
        [ -f "$checkout/macos/build.sh" ] || fail "--from-source needs a copy of the repository."
        ;;
      *) fail "unknown option $1" ;;
    esac
    shift
  done

  [ "$(id -u)" != 0 ] || fail "run this without sudo."
  staging=""
  work=$(mktemp -d)
  trap 'rm -rf "$work" ${staging:+"$staging"}' EXIT
  trap 'exit 1' HUP INT TERM
  case "$(uname -s)" in
    Darwin) install_macos ;;
    Linux) install_linux ;;
    *) fail "only macOS and Linux are supported." ;;
  esac
}

# At the end, so that an incomplete download of this script does nothing.
main "$@"

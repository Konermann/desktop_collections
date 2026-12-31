#!/bin/sh
# Install or upgrade Desktop Collections for the current user, and start it. A release contains this as install.sh.
set -eu

fail() {
  echo "$1" >&2
  exit 1
}

# The same questions as in the one-line installer. Without a desktop, for example over SSH, nobody can tell.
case "${XDG_CURRENT_DESKTOP:-KDE}" in
  *KDE*) ;;
  *) fail "The app needs KDE Plasma 6, and this desktop is $XDG_CURRENT_DESKTOP." ;;
esac
[ "${KDE_SESSION_VERSION:-6}" -ge 6 ] || fail "The app needs KDE Plasma 6 or newer."
[ "${XDG_SESSION_TYPE:-wayland}" != x11 ] || fail "The app needs Wayland. Choose it when you log in."
command -v python3 > /dev/null || fail "The installer needs Python 3."

here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
exec python3 -I "$here/bin/desktop-collections-setup" install "$here/bin/desktop-collections" --restart "$@"

#!/usr/bin/env bash
# Run the desktop tests on KDE Plasma 6.3 of Debian 13, the oldest version that the app supports.
#
#     bash linux/scripts/test_on_debian.sh [PROGRAM]
#
# Needs only Podman or Docker, no Plasma and no graphics card. Takes about a minute after the first
# time. The containers have no network and see nothing of this computer.
set -euo pipefail

LINUX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$LINUX_DIR/.." && pwd)"
PROGRAM="${1:-$REPO_ROOT/build/gpui-target/release/desktop-collections}"
IMAGE="localhost/desktop-collections-debian-13"
ENGINE="$(command -v podman || command -v docker || true)"

if [[ -z "$ENGINE" ]]; then
    echo "error: this needs Podman or Docker." >&2
    exit 1
fi
if [[ ! -f "$PROGRAM" ]]; then
    echo "error: build the program first. $PROGRAM is missing." >&2
    exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/empty" "$WORK/demo/repository/linux"
"$ENGINE" build --tag "$IMAGE" --file "$LINUX_DIR/tests/debian-13.containerfile" "$WORK/empty"

cp "$PROGRAM" "$WORK/demo/desktop-collections"
chmod 755 "$WORK/demo/desktop-collections"
cp -R "$REPO_ROOT/shared" "$WORK/demo/repository/"
for entry in "$LINUX_DIR"/*; do
    [[ "$entry" == */vendor ]] || cp -R "$entry" "$WORK/demo/repository/linux/"
done
tar -C "$WORK" -czf "$WORK/demo.tar.gz" demo

run_test() {
    "$ENGINE" run --rm --interactive --network none --hostname demo "$IMAGE" sh -c "
        tar -xzf - -C /tmp && dbus-run-session -- python3 -I /tmp/demo/repository/linux/tests/$1.py &&
            exit 0
        echo 'KWin said:'
        tail -n 25 /tmp/kwin.log
        exit 1
    " < "$WORK/demo.tar.gz" > "$WORK/$1.log" 2>&1
}

failed=0
declare -A tests
for name in gui_test links_test chrome_test; do
    run_test "$name" &
    tests[$name]=$!
done
for name in "${!tests[@]}"; do
    result=passed
    wait "${tests[$name]}" || { result=failed; failed=1; }
    echo "==> $name $result"
    # KDE's libraries complain about parts of the desktop that are not there.
    grep -v '^kf\.' "$WORK/$name.log" || true
done
exit "$failed"

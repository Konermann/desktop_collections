#!/usr/bin/env python3
"""Open the installer on a private KDE desktop, like somebody who has just downloaded it. Takes a few seconds.

    python3 linux/tests/install_test.py [--installer PATH]
"""

import argparse
import os
from pathlib import Path
import platform
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
from virtual_desktop import INSIDE, REPOSITORY, SETUP, Desktop, run_inside, write

VERSION = (REPOSITORY / "linux/VERSION").read_text().strip()
PACKED = REPOSITORY / f"dist/desktop-collections-linux-{VERSION}-{platform.machine()}.run"
INSTALLER = INSIDE / "desktop-collections.run"
# Writes down notifications, because the private desktop has nothing that shows them.
TOOLS = Path("/tmp/tools")
NOTIFICATION = Path("/tmp/notification")
BUSCTL = f"""#!/bin/sh
case "$*" in
    *Notify*) printf '%s\\n' "$@" > {NOTIFICATION} ;;
    *) exec /usr/bin/busctl "$@" ;;
esac
"""


def expect(condition, problem):
    if not condition:
        raise AssertionError(problem)


def expect_refusal(installer, message, **variables):
    """Run the installer where it cannot work, without a terminal like after a double-click."""
    NOTIFICATION.unlink(missing_ok=True)
    environment = os.environ | {"PATH": f"{TOOLS}:{os.environ['PATH']}"} | variables
    result = subprocess.run([str(installer)], env=environment, capture_output=True, text=True, timeout=30)
    expect(result.returncode == 1, f"Expected a failure instead of {result}")
    shown = NOTIFICATION.read_text().splitlines()
    expect("Desktop Collections was not installed" in shown and message in shown, f"Expected {message} in {shown}")
    expect(not SETUP.exists(), "Expected that nothing was installed")


def copy(name, content, mode):
    file = Path.home() / "Downloads" / name
    file.parent.mkdir(exist_ok=True)
    file.write_bytes(content)
    file.chmod(mode)
    return file


def wait_for_window(wayland, title):
    wayland.wait_for(lambda: any(title in seen for seen in wayland.seen), f"the window {title}")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--installer", type=Path, default=PACKED, help=f"default: {PACKED.name}")
    run_inside(parser.parse_args().installer)
    write(TOOLS / "busctl", BUSCTL)
    (TOOLS / "busctl").chmod(0o755)
    content = INSTALLER.read_bytes()
    desktop = Desktop(["Work"], installed=False)
    try:
        gnome = "The app needs KDE Plasma 6, and this desktop is GNOME."
        expect_refusal(INSTALLER, gnome, XDG_CURRENT_DESKTOP="GNOME")
        half = copy("half.run", content[: len(content) // 2], 0o755)
        expect_refusal(half, "The file is damaged. Download it again.")

        # Nobody may run a file from a browser, so KDE asks. It has already selected "Cancel".
        subprocess.Popen(["kioclient", "exec", str(copy("installer.run", content, 0o644))])
        wait_for_window(desktop.wayland, "KIO Client")
        for key in ("Left", "Return"):
            desktop.wayland.handle_events(0.3)
            desktop.wayland.press(key)
        wait_for_window(desktop.wayland, "Welcome to Desktop Collections")

        version = subprocess.run(["desktop-collections", "--version"], capture_output=True, text=True).stdout
        expect(version.split()[-1] == VERSION, f"Expected another version than {version}")
        expect(desktop.setup_status()["installed"], "Expected a complete installation")
        left = list(Path("/tmp").glob("desktop-collections-*"))
        expect(not left, f"Expected no temporary files instead of {left}")
    finally:
        desktop.close()
    print("The installer works.")


if __name__ == "__main__":
    main()

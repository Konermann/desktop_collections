#!/usr/bin/env python3
"""Use the app with real key presses on a private KDE desktop. Takes about half a minute.

    python3 linux/tests/gui_test.py [--program PATH]

It uses the invented desktop of the pictures, see linux/scripts/preview_story.py.
"""

import argparse
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
from preview_story import prepare
from virtual_desktop import (
    APP_ID,
    F12,
    META_CTRL_UP,
    META_TAB,
    PROGRAM,
    STARTED,
    run_inside,
    wait_for,
)

SETTINGS = Path.home() / ".config/desktop-collections/settings.json"
AUTOSTART = Path.home() / f".config/autostart/{APP_ID}.desktop"


class Check:
    def __init__(self, desktop):
        self.desktop = desktop
        self.wayland = desktop.wayland

    def press(self, *keys):
        """Press one key after the other. "Meta+Tab" is one press."""
        for key in keys:
            self.wayland.press(*key.split("+"))
            self.wayland.handle_events(0.06)

    def open(self, key="Meta+Tab"):
        """Open the switcher and wait until it has the keyboard, so no window has it."""
        self.press(key)
        self.wayland.wait_for(lambda: self.wayland.focused == "", "the switcher")

    def switch(self, *keys):
        """Open the switcher, press keys and choose what is selected then."""
        self.open()
        self.press(*keys, "Return")

    def expect_window(self, title, desktop):
        self.wayland.wait_for(lambda: self.wayland.focused == title, f"the window {title}")
        self.expect_desktop(desktop)

    def expect_desktop(self, name):
        wait_for(lambda: self.desktop.current_desktop() == name, f"the desktop {name}")

    @staticmethod
    def places(app):
        return json.loads(SETTINGS.read_text())["apps"][f"{app}.desktop"]["collections"]

    def expect_started(self, text):
        wait_for(lambda: STARTED.exists() and text in STARTED.read_text(), f"the start of {text}")
        STARTED.unlink()


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--program", type=Path, default=PROGRAM)
    run_inside(parser.parse_args().program)

    desktop = prepare(dark=True)
    check = Check(desktop)

    def step(text):
        print(text, flush=True)

    step("Switch to another app of the same collection")
    check.switch("5")
    check.expect_window("Inbox", "Work")
    check.switch("Right")
    check.expect_window("Sprint board", "Work")

    step("Find an app of another collection")
    check.switch("o", "k")
    check.expect_window("Chapter 4.pdf", "Study")

    step("Search and choose while Meta is still held")
    check.wayland.key("Meta", True)
    check.press("Tab", "f", "i", "1")
    check.wayland.key("Meta", False)
    check.press("Return")
    check.expect_window("Sprint board", "Work")

    step("Escape returns to the last window")
    check.open()
    check.press("Right", "Escape")
    check.expect_window("Sprint board", "Work")

    step("Choose another collection")
    check.switch("Down", "3")
    check.expect_window("Chapter 4.pdf", "Study")
    check.press("Meta+Ctrl+1")
    check.expect_desktop("Work")

    step("Move a window to its collection")
    check.open()
    check.press("3", "Ctrl+m", "Escape")
    check.switch("3")
    check.expect_window("checkout.py", "Work")

    step("Open a link in the browser of the collection")
    desktop.tell_app("--route", "https://example.org/a?b=c%20d")
    check.expect_started("org.mozilla.firefox https://example.org/a?b=c%20d")

    step("Start an app that is not running")
    check.switch("s", "t", "e")
    check.expect_started("steam")

    step("Add an app to the collection on the screen")
    check.press("Meta+Ctrl+1")
    check.expect_desktop("Work")
    desktop.tell_app("--settings")
    check.wayland.handle_events(1)
    # Only the browser, the editor and the button for links come after "Add" on this page.
    check.press(*["Shift+Tab"] * 4, "Return")
    check.press(*"steam", "Return", "Escape")
    wait_for(lambda: check.places("steam") == ["Personal", "Work"], "Steam in two collections")
    check.press("Alt+F4")
    check.wayland.wait_for(lambda: check.wayland.focused, "the end of the settings")

    step("Change settings with the keyboard")
    desktop.tell_app("--settings")
    check.wayland.handle_events(1)
    # The seven pages and Quit come first.
    check.press(*["Tab"] * 5, "Return")
    check.press(*["Tab"] * 4, "Space")
    wait_for(AUTOSTART.exists, "the autostart file")
    check.wayland.handle_events(0.5)
    check.press("Space")
    wait_for(lambda: not AUTOSTART.exists(), "the end of the autostart file")
    check.wayland.handle_events(0.5)
    check.press(*["Tab"] * 4, "Return")
    wait_for(lambda: json.loads(SETTINGS.read_text())["appearance"] == "dark", "the new setting")
    desktop.stop_app()

    step("Take a shortcut from KWin")
    desktop.start_app()
    assert not desktop.has_shortcut(META_CTRL_UP), "The app took a shortcut without a question"
    desktop.tell_app("--settings")
    check.wayland.handle_events(1)
    check.press(*["Tab"] * 3, "Return")
    check.press(*["Tab"] * 19, "Return")
    wait_for(lambda: desktop.has_shortcut(META_CTRL_UP), "the shortcut")

    step("Use the shortcuts after each of three restarts")
    for _ in range(3):
        desktop.stop_app()
        desktop.start_app()
        check.switch("o", "k")
        check.expect_window("Chapter 4.pdf", "Study")
        check.press("Meta+Ctrl+1")
        check.expect_desktop("Work")
        wait_for(lambda: desktop.has_shortcut(META_CTRL_UP), "the shortcut")

    step("Keep keys from the KDE settings")
    for keys in ([META_TAB, F12], [F12]):
        desktop.set_keys("switcher", *keys)
        for _ in range(2):
            desktop.stop_app()
            desktop.start_app(shortcuts=False)
            wait_for(lambda: all(map(desktop.has_shortcut, keys)), "the keys from the KDE settings")
            check.open("F12")
            check.press("o", "k", "Return")
            check.expect_window("Chapter 4.pdf", "Study")
            check.press("Meta+Ctrl+1")
            check.expect_desktop("Work")
    assert not desktop.has_shortcut(META_TAB), "A removed key came back"
    desktop.set_keys("switcher", META_TAB)

    step("Remove the second screen")
    desktop.change_screen(1, "disable")
    check.switch("o", "k")
    check.expect_window("Chapter 4.pdf", "Study")

    step("Set up the app like a new user")
    desktop.tell_app("--disable-shortcuts")
    desktop.stop_app()
    SETTINGS.unlink()
    desktop.show_desktop("Work")
    desktop.start_app("--settings", shortcuts=False)
    assert not desktop.has_shortcut(META_TAB), "The app took a shortcut without a question"
    # The hint on the first page leads to the page with the shortcuts.
    check.press(*["Tab"] * 9, "Return")
    check.press(*["Tab"] * 9, "Space")
    wait_for(lambda: desktop.has_shortcut(META_TAB), "the shortcuts")
    check.press("Alt+F4")
    check.wayland.wait_for(lambda: check.wayland.focused, "the end of the settings")
    check.switch("o", "k")
    check.expect_window("Chapter 4.pdf", "Study")

    desktop.close()
    print("Everything works.")


if __name__ == "__main__":
    main()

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
from preview_story import COLLECTIONS, fingerprint, prepare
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
JOURNAL = Path.home() / ".local/state/desktop-collections/activity.tsv"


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
        apps = json.loads(SETTINGS.read_text())["apps"]
        return apps.get(f"{app}.desktop", {}).get("collections")

    def expect_started(self, text):
        wait_for(lambda: STARTED.exists() and text in STARTED.read_text(), f"the start of {text}")
        STARTED.unlink()

    def expect_opened(self, app, collection, previous, previous_collection):
        """Wait until the journal ends with this app and the one that was in front before."""
        names = [f"{app}.desktop", collection, f"{previous}.desktop", previous_collection]
        line = "\t".join(fingerprint(name)[:12] for name in names)
        wait_for(lambda: JOURNAL.read_text().endswith(f"\t{line}\n"), f"{app} in the journal")

    def bubble_places(self):
        """Where somebody has put the bubbles of the settings."""
        return json.loads(SETTINGS.read_text()).get("bubblePlaces", {}).get("places", {})

    def open_settings(self, page=0):
        """Open a page of the settings. The list of pages has the focus, and Tab goes on with the page."""
        self.desktop.tell_app("--settings")
        self.wayland.wait_for(lambda: self.wayland.focused == "", "the settings")
        self.wayland.handle_events(1)
        # The window comes back with the last page.
        self.press(*["Up"] * 7, *["Down"] * page)

    def place_settings(self):
        """Give the settings a known size, and return where their content starts."""
        left, top = 60, 40
        self.desktop.script(
            "const settings = workspace.activeWindow, frame = settings.frameGeometry;\n"
            "const content = settings.clientGeometry;\n"
            f"settings.frameGeometry = {{x: {left} + frame.x - content.x, y: {top} + frame.y - content.y,\n"
            "    width: 980 + frame.width - content.width, height: 740 + frame.height - content.height};\n"
        )
        self.wayland.handle_events(1)
        return left, top

    def drag(self, start, end, *keys):
        """Drag something in the settings. Points count inside of them."""
        left, top = self.place_settings()
        ways = [[a + (b - a) * part / 8 for a, b in zip(start, end)] for part in range(9)]
        for number, (x, y) in enumerate(ways):
            self.wayland.move_pointer(left + int(x), top + int(y))
            self.wayland.handle_events(0.05)
            if number == 0:
                self.wayland.button(True)
        for key in keys:
            self.wayland.key(key, True)
        self.wayland.handle_events(0.1)
        self.wayland.button(False)
        self.wayland.handle_events(0.1)
        for key in keys:
            self.wayland.key(key, False)

    def click(self, x, y):
        self.wayland.move_pointer(x, y)
        self.wayland.handle_events(0.2)
        self.wayland.click()
        self.wayland.handle_events(0.1)

    def close_window(self):
        self.press("Alt+F4")
        self.wayland.wait_for(lambda: self.wayland.focused, "a window of another app")

    def expect_collections(self, *names):
        """Wait until there are these collections, each with a desktop of its own."""

        def fits():
            collections = json.loads(SETTINGS.read_text())["collections"]
            desktops = {collection["desktop"] for collection in collections}
            return [collection["name"] for collection in collections] == list(names) and len(
                desktops
            ) == len(names) == self.desktop.count_desktops()

        wait_for(fits, f"the collections {names}")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--program", type=Path, default=PROGRAM)
    run_inside(parser.parse_args().program)

    desktop = prepare(dark=True)
    check = Check(desktop)

    def step(text):
        print(text, flush=True)

    step("Switch to another app of the same collection")
    check.switch("4")
    check.expect_window("Inbox", "Work")
    check.switch("Right")
    check.expect_window("Sprint board", "Work")

    step("Find an app of another collection")
    check.switch("o", "k")
    check.expect_window("Chapter 4.pdf", "Study")
    check.expect_opened("org.kde.okular", "Study", "org.mozilla.firefox", "Work")

    step("Search and choose while Meta is still held")
    check.wayland.key("Meta", True)
    check.open("Tab")
    check.press("f", "i", "1")
    check.wayland.key("Meta", False)
    check.press("Return")
    check.expect_window("Sprint board", "Work")

    step("Escape returns to the last window")
    check.open()
    check.press("Right", "Escape")
    check.expect_window("Sprint board", "Work")

    step("Choose another collection")
    check.switch("Down", "4")
    check.expect_window("Chapter 4.pdf", "Study")
    check.press("Meta+Ctrl+1")
    check.expect_desktop("Work")

    step("Move a window to its collection")
    check.open()
    check.press("3", "Ctrl+m", "Escape")
    check.wayland.wait_for(lambda: check.wayland.focused, "a window after the move")
    check.wayland.handle_events(0.5)
    check.switch("3")
    check.expect_window("checkout.py", "Work")

    step("Stay on the desktop after its window has moved away")
    check.switch("7")
    check.expect_window("Climbing group", "Work")
    check.open()
    # So quick that KWin still has to confirm the move.
    check.press("7", "Ctrl+m", "Escape")
    check.expect_window("checkout.py", "Work")

    step("Open a link in the browser of the collection")
    desktop.tell_app("--route", "https://example.org/a?b=c%20d")
    check.expect_started("org.mozilla.firefox https://example.org/a?b=c%20d")
    check.expect_opened("org.mozilla.firefox", "Work", "org.kde.kate", "Work")

    step("Start an app that is not running")
    check.switch("s", "t", "e")
    check.expect_started("steam")

    step("Open a window of the file manager in this collection, and only one")
    check.press("Meta+Ctrl+2")
    check.expect_desktop("Study")
    check.switch("d", "o", "l")
    check.expect_started("org.kde.dolphin")
    check.wayland.add_window("org.kde.dolphin", "Slides", 600, 400)
    check.expect_window("Slides", "Study")
    check.switch("o", "k")
    check.expect_window("Chapter 4.pdf", "Study")
    check.switch("d", "o", "l")
    check.expect_window("Slides", "Study")
    assert not STARTED.exists(), f"Unexpected start of {STARTED.read_text()}"

    step("Add an app to the collection on the screen")
    check.press("Meta+Ctrl+1")
    check.expect_desktop("Work")
    check.open_settings()
    # From the name of the collection over two apps to the plus.
    check.press("Tab", "Down", "Right", "Down", "Return")
    # Escape clears the search first.
    check.press(*"steam", "Return", "Escape", "Escape")
    wait_for(lambda: check.places("steam") == ["Personal", "Work"], "Steam in two collections")
    check.close_window()

    step("Drag apps between the collections")
    check.open_settings()
    okular, personal = (618, 415), (463, 630)
    check.drag(okular, personal, "Ctrl")
    wait_for(
        lambda: check.places("org.kde.okular") == ["Personal", "Study"], "Okular in two collections"
    )

    step("Carry a bubble to another place, and take that back")
    only_in_search, below = (852, 390), (852, 540)
    check.drag(only_in_search, below)
    # From now on, all bubbles have a place, but their order is the same as before.
    wait_for(lambda: len(check.bubble_places()) == 5, "the places of all bubbles")
    check.expect_collections(*COLLECTIONS)
    check.press("Ctrl+z")
    wait_for(lambda: not check.bubble_places(), "the places of the app")
    assert check.places("org.kde.okular") == ["Personal", "Study"], "This took back too much"
    check.press("Ctrl+z")
    wait_for(lambda: check.places("org.kde.okular") == ["Study"], "Okular in Study only")
    check.press("Ctrl+Shift+z")
    wait_for(
        lambda: check.places("org.kde.okular") == ["Personal", "Study"], "Okular in both again"
    )
    check.close_window()

    step("Move a bubble with the keyboard")
    check.open_settings()
    # Tab leads to the name of the first bubble.
    check.press("Tab", "Alt+Right")
    wait_for(lambda: len(check.bubble_places()) == 5, "the places after a key")
    check.press("Ctrl+z")
    wait_for(lambda: not check.bubble_places(), "the places from before the key")
    check.close_window()

    step("Sort an app that has no place")
    desktop.add_application("org.kde.marble", "Marble", "marble")
    check.wayland.add_window("org.kde.marble", "World map", 500, 400)
    desktop.place({"World map": ("Study", 300, 200)})
    # The app needs a moment until it knows a new program.
    check.wayland.handle_events(1)
    # Such apps have a row before the first collection. This one leads to its window.
    check.switch("Up")
    check.expect_window("World map", "Study")
    check.press("Meta+Ctrl+1")
    check.expect_desktop("Work")
    # The title of the row opens the settings with its bubble.
    check.open()
    check.press("Up")
    check.click(640, 321)
    check.wayland.handle_events(1.5)
    check.press("Tab", "Down", "Menu", "w", "Return")
    wait_for(lambda: check.places("org.kde.marble") == ["Work"], "Marble in Work")
    check.close_window()

    step("Add a collection with a desktop")
    check.open_settings()
    # All bubbles together are one stop.
    check.press("Tab", "Tab", "Return")
    check.wayland.handle_events(0.5)
    assert desktop.count_desktops() == 3, "The app added a desktop without a question"
    check.press("Return")
    wait_for(lambda: desktop.count_desktops() == 4, "the new desktop")
    check.wayland.handle_events(0.5)
    # The new collection waits for its name. The arrow keys do not leave the field.
    check.press("Down", "Down", *"my", "Space", *"trip", "Return")
    check.expect_collections(*COLLECTIONS, "my trip")

    step("Remove the collection and its desktop")
    # Its menu starts with "Rename". The next entry with this letter is "Remove...".
    check.press("Menu", "Escape", "Shift+F10", "r", "Return")
    check.wayland.handle_events(0.5)
    check.press("Return")
    check.wayland.handle_events(0.5)
    assert desktop.count_desktops() == 4, "Return alone removed a desktop"
    # "Cancel" comes first, and then the red button.
    check.press("Tab", "Tab", "Return")
    check.expect_collections(*COLLECTIONS)
    check.close_window()

    step("Scroll down and clear the statistics")
    check.open_settings(6)
    # The last button of the page is far below.
    left, top = check.place_settings()
    check.wayland.move_pointer(left + 600, top + 400)
    for _ in range(30):
        check.wayland.scroll(30)
        check.wayland.handle_events(0.02)
    check.click(left + 895, top + 690)
    check.wayland.handle_events(0.5)
    check.press("Return")
    check.wayland.handle_events(0.5)
    assert JOURNAL.exists(), "Return alone cleared the statistics"
    check.press("Tab", "Tab", "Return")
    wait_for(lambda: not JOURNAL.exists(), "the empty journal")
    check.close_window()

    step("Change settings with the keyboard")
    check.open_settings(5)
    check.press("Tab", "Space")
    wait_for(AUTOSTART.exists, "the autostart file")
    check.wayland.handle_events(1)
    check.press("Space")
    wait_for(lambda: not AUTOSTART.exists(), "the end of the autostart file")
    check.wayland.handle_events(0.5)
    check.press(*["Tab"] * 4, "Return")
    wait_for(lambda: json.loads(SETTINGS.read_text())["appearance"] == "dark", "the new setting")
    desktop.stop_app()

    step("Let the desktops follow while the switcher stays open")
    settings = json.loads(SETTINGS.read_text())
    SETTINGS.write_text(json.dumps(settings | {"applyWhileBrowsing": True}))
    desktop.start_app()
    check.open()
    for name in ("Study", "Personal"):
        check.press("Down")
        check.expect_desktop(name)
        # KWin gives the keyboard to a window there, and the switcher takes it back.
        check.wayland.handle_events(0.4)
        assert check.wayland.focused == "", f"{check.wayland.focused} has the keyboard"
    check.press("Escape")
    check.expect_desktop("Work")
    check.wayland.wait_for(lambda: check.wayland.focused, "the last window")
    desktop.stop_app()
    SETTINGS.write_text(json.dumps(settings))

    step("Take a shortcut from KWin")
    desktop.start_app()
    assert not desktop.has_shortcut(META_CTRL_UP), "The app took a shortcut without a question"
    check.open_settings(3)
    # "Reassign" is the last control of the page, and the way starts at the end again.
    check.press("Shift+Tab", "Return")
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

    step("Leave the welcome window without a change")
    desktop.tell_app("--disable-shortcuts")
    desktop.stop_app()
    SETTINGS.unlink()
    desktop.show_desktop("Work")
    desktop.start_app("--settings", shortcuts=False)
    check.press("Alt+F4")
    desktop.app.wait(10)
    assert not SETTINGS.exists(), "The app saved settings before anybody chose something"

    step("Set up the app like a new user")
    desktop.start_app("--settings", shortcuts=False)
    assert not desktop.has_shortcut(META_TAB), "The app took a shortcut without a question"
    # The second choice is "Start at login".
    check.press("Tab", "Tab", "Space")
    # The last control is "Continue", and the way starts at the end again.
    check.press("Shift+Tab", "Shift+Tab", "Return")
    wait_for(lambda: desktop.has_shortcut(META_TAB), "the shortcuts")
    check.expect_collections(*COLLECTIONS)
    wait_for(lambda: desktop.setup_status()["editor"], "the links")
    assert not AUTOSTART.exists(), "The app does not respect the choices"
    check.close_window()
    check.switch("o", "k")
    check.expect_window("Chapter 4.pdf", "Study")

    step("Start all over again")
    check.open_settings(5)
    # The last button of the page. Its question needs a word.
    check.press("Shift+Tab", "Return")
    check.wayland.handle_events(0.5)
    check.press("Return")
    check.wayland.handle_events(0.5)
    assert SETTINGS.exists(), "Return alone deleted the settings"
    # Escape cancels, so the other letters go nowhere, and Return asks again.
    check.press("r", "Escape", *"reset", "Return")
    check.wayland.handle_events(0.5)
    assert SETTINGS.exists(), "Escape did not cancel"
    check.press(*"reset", "Return")
    wait_for(lambda: not SETTINGS.exists(), "the reset")
    wait_for(lambda: not desktop.has_shortcut(META_TAB), "the end of the shortcuts")
    check.wayland.handle_events(1)
    check.press("Return")
    wait_for(lambda: desktop.has_shortcut(META_TAB), "the shortcuts")
    wait_for(AUTOSTART.exists, "the autostart file")

    desktop.close()
    print("Everything works.")


if __name__ == "__main__":
    main()

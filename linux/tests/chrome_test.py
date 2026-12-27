#!/usr/bin/env python3
"""Use a stand-in for Chrome on a private KDE desktop. Takes about half a minute.

    python3 linux/tests/chrome_test.py [--program PATH]

The stand-in has the desktop files and window classes of Chrome and does what Chrome does: a second
start only hands its arguments to the running program, and a link opens in the window that was used
last, on whatever desktop that is. A second Chrome without a window belongs to a tool.
"""

import argparse
from pathlib import Path
import subprocess
import sys
import time

FOLDER = Path(__file__).resolve().parent
sys.path[:0] = [str(FOLDER), str(FOLDER.parent / "scripts")]
from links_test import click
from virtual_desktop import PROGRAM, SETUP, STARTED, Desktop, run_inside, wait_for, write

COLLECTIONS = ["Work", "Study", "Travel", "Home"]
ENTRY = """[Desktop Entry]
Type=Application
Name={name}
Icon={program}
Exec=demo-app {program} %U
StartupWMClass={window_class}
Categories=Network;WebBrowser;
MimeType=text/html;x-scheme-handler/http;x-scheme-handler/https;
{more}Actions=new-window;new-private-window;

[Desktop Action new-window]
Name=New Window
Exec=demo-app {program}

[Desktop Action new-private-window]
Name=New Incognito Window
Exec=demo-app {program} --incognito
"""
WEB_APP = "chrome-abcdefghijklmnopabcdefghijklmnop-Default"
WEB_APP_ENTRY = f"""[Desktop Entry]
Type=Application
Name=Trip Planner
Icon=google-chrome
Exec=demo-app google-chrome --profile-directory=Default --app-id=abcdefghijklmnopabcdefghijklmnop
StartupWMClass=crx_abcdefghijklmnopabcdefghijklmnop
"""


class Chrome:
    """The running program. It has the links of each window, and None for a new tab."""

    def __init__(self, wayland, program, restored=1):
        self.wayland = wayland
        self.program = program
        self.restored = restored
        self.tabs = {}
        self.last = ""
        self.starts = []

    def open_window(self, link=None):
        self.last = f"{self.program} {len(self.tabs) + 1}"
        self.tabs[self.last] = [link]
        self.wayland.add_window(self.program, self.last, 700, 500)

    def run(self, seconds=0.0):
        """Be Chrome for a while."""
        end = time.monotonic() + seconds
        while True:
            self.wayland.handle_events(0.02)
            if self.wayland.focused in self.tabs:
                self.last = self.wayland.focused
            lines = STARTED.read_text().splitlines() if STARTED.exists() else []
            starts = [line.split()[1:] for line in lines if line.split()[0] == self.program]
            for arguments in starts[len(self.starts) :]:
                self.starts.append(arguments)
                link = next((word for word in arguments if not word.startswith("--")), None)
                if not self.tabs:
                    # It opens the windows of the last time again.
                    for number in range(self.restored):
                        self.open_window(link if number == self.restored - 1 else None)
                elif link and "--new-window" not in arguments:
                    self.tabs[self.last].append(link)
                else:
                    self.open_window(link)
            if time.monotonic() > end:
                return

    def expect(self, *starts, tabs):
        """Wait until it got these starts and has these tabs, and nothing else happens."""
        starts = [start.split() for start in starts]

        def done():
            self.run()
            return len(self.starts) >= len(starts)

        wait_for(done, f"{starts}, not only {self.starts}")
        self.run(0.7)
        assert self.starts == starts, f"expected {starts}, but got {self.starts}"
        assert list(self.tabs.values()) == tabs, f"expected {tabs}, but got {self.tabs}"


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--program", type=Path, default=PROGRAM)
    run_inside(parser.parse_args().program)

    desktop = Desktop(COLLECTIONS)
    wayland = desktop.wayland
    google = {"name": "Google Chrome", "program": "google-chrome", "window_class": "Google-chrome"}
    chromium = {"name": "Chromium", "program": "chromium-browser", "window_class": "Chromium-browser"}
    for identifier, text in {
        "google-chrome": ENTRY.format(**google, more=""),
        # Google installs its entry twice.
        "com.google.Chrome": ENTRY.format(**google, more="NoDisplay=true\n"),
        "chromium-browser": ENTRY.format(**chromium, more=""),
        WEB_APP: WEB_APP_ENTRY,
    }.items():
        write(desktop.applications / f"{identifier}.desktop", text)
    desktop.add_application("editor", "Editor", "kate")
    for title, place in {"main.rs": "Work", "notes.md": "Study"}.items():
        wayland.add_window("editor", title, 600, 400)
        desktop.place({title: (place, 100, 100)})
    desktop.show_desktop("Work")
    names = [name.lower() for name in COLLECTIONS]
    desktop.save_settings(
        collections=[
            {"id": name.lower(), "name": name, "desktop": desktop.desktops[name]}
            for name in COLLECTIONS
        ],
        active="work",
        shortcutsEnabled=True,
        apps={
            # Nothing says that browsers have a window in each collection. They do anyway.
            "google-chrome.desktop": {"collections": names[:3]},
            "chromium-browser.desktop": {"collections": names[3:]},
            "editor.desktop": {"collections": names[:2]},
        },
    )
    # A tool runs a Chrome of its own without a window. It is not the one of the user.
    tool = ["chrome", "-c", "import time; time.sleep(600)", "--headless", "--user-data-dir=/tmp/tool"]
    subprocess.Popen(tool, executable=sys.executable)
    desktop.start_app()
    subprocess.run([SETUP, "links-enable", "web"], check=True)
    chrome = Chrome(wayland, "google-chrome", restored=2)

    def step(text):
        print(text, flush=True)

    def choose(letters):
        """Search in the switcher and take the first app."""
        wayland.press("Meta", "Tab")
        wayland.wait_for(lambda: wayland.focused == "", "the switcher")
        for letter in letters:
            wayland.press(letter)
            wayland.handle_events(0.06)
        wayland.press("Return")

    def go_to(number, focused=""):
        wayland.press("Meta", "Ctrl", str(number))
        name = COLLECTIONS[number - 1]
        wait_for(lambda: desktop.current_desktop() == name, f"the desktop {name}")
        if focused:
            wayland.wait_for(lambda: wayland.focused == focused, focused)
        chrome.run(0.2)

    def expect_focus(title, place):
        chrome.run(0.2)
        wayland.wait_for(lambda: wayland.focused == title, title)
        assert desktop.current_desktop() == place, desktop.current_desktop()

    step("Start a closed Chrome, which opens two windows of the last time")
    choose("goo")
    chrome.expect("", tabs=[[None], [None]])
    expect_focus(chrome.last, "Work")

    step("Choose the running Chrome again")
    choose("edi")
    expect_focus("main.rs", "Work")
    choose("goo")
    expect_focus(chrome.last, "Work")
    chrome.expect("", tabs=[[None], [None]])

    step("Open a link in the window of this collection")
    work = chrome.last
    choose("edi")
    expect_focus("main.rs", "Work")
    click("https://example.org/work")
    starts = ["", "https://example.org/work"]
    tabs = [[None], [None, "https://example.org/work"]]
    chrome.expect(*starts, tabs=tabs)

    step("Open a link in a collection without a window of Chrome, in one new window")
    go_to(2, "notes.md")
    click("https://example.org/study?a=b")
    starts.append("--new-window https://example.org/study?a=b")
    tabs.append(["https://example.org/study?a=b"])
    chrome.expect(*starts, tabs=tabs)
    study = chrome.last
    expect_focus(study, "Study")

    step("Open a link in this collection, even if Chrome was used in another one since then")
    choose("edi")
    expect_focus("notes.md", "Study")
    go_to(1)
    choose("goo")
    expect_focus(work, "Work")
    go_to(2, "notes.md")
    assert chrome.last == work
    click("https://example.org/again")
    starts.append("https://example.org/again")
    tabs[2].append("https://example.org/again")
    chrome.expect(*starts, tabs=tabs)
    expect_focus(study, "Study")

    step("Open one window of Chrome in the next collection")
    go_to(3)
    choose("goo")
    starts.append("")
    tabs.append([None])
    chrome.expect(*starts, tabs=tabs)
    travel = chrome.last
    expect_focus(travel, "Travel")
    choose("goo")
    expect_focus(travel, "Travel")
    chrome.expect(*starts, tabs=tabs)

    step("Start a closed Chromium with a link")
    go_to(4)
    chromium = Chrome(wayland, "chromium-browser")
    # A web app of Chrome is not a browser.
    wayland.add_window(WEB_APP, "Trip Planner", 600, 400)
    click("https://example.org/home")
    chromium.expect("https://example.org/home", tabs=[["https://example.org/home"]])
    expect_focus(chromium.last, "Home")

    step("Go to Chrome in another collection, not to its web app in this one")
    choose("goo")
    chrome.run(0.5)
    wayland.wait_for(lambda: wayland.focused in chrome.tabs, "Chrome")
    assert desktop.current_desktop() != "Home"
    chrome.expect(*starts, tabs=tabs)

    desktop.close()
    print("Chrome works.")


if __name__ == "__main__":
    main()

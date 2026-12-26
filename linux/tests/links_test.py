#!/usr/bin/env python3
"""Click links on a private KDE desktop and check which app gets them. Takes about a minute.

    python3 linux/tests/links_test.py [--program PATH]

Every link goes the whole way through KDE. Needs PyGObject to play the lock screen and the
notifications of Plasma.
"""

import argparse
import os
from pathlib import Path
import subprocess
import sys
import threading
import time

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
from virtual_desktop import PROGRAM, STARTED, Desktop, run_inside, wait_for

SETUP = Path.home() / ".local/bin/desktop-collections-setup"
BROWSER = "MimeType=x-scheme-handler/http;x-scheme-handler/https;text/html;\n"
NEW_WINDOW = """Actions=new-window;

[Desktop Action new-window]
Name=New Window
Exec=demo-app window-browser new-window
"""
SERVICES = """<node>
<interface name="org.freedesktop.ScreenSaver">
  <method name="GetActive"><arg type="b" direction="out"/></method>
  <signal name="ActiveChanged"><arg type="b"/></signal>
</interface>
<interface name="org.freedesktop.Notifications">
  <method name="Notify">
    <arg type="s" direction="in"/><arg type="u" direction="in"/><arg type="s" direction="in"/>
    <arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="as" direction="in"/>
    <arg type="a{sv}" direction="in"/><arg type="i" direction="in"/><arg type="u" direction="out"/>
  </method>
  <signal name="ActionInvoked"><arg type="u"/><arg type="s"/></signal>
  <signal name="NotificationClosed"><arg type="u"/><arg type="u"/></signal>
</interface>
</node>"""


class Plasma:
    """The lock screen and the notifications."""

    def __init__(self):
        from gi.repository import Gio, GLib

        self.variant = GLib.Variant
        self.locked = False
        self.notifications = []
        self.bus = Gio.bus_get_sync(Gio.BusType.SESSION)
        for interface in Gio.DBusNodeInfo.new_for_xml(SERVICES).interfaces:
            path = "/" + interface.name.replace(".", "/")
            path = "/ScreenSaver" if interface.name.endswith("ScreenSaver") else path
            self.bus.register_object(path, interface, self.answer, None, None)
            Gio.bus_own_name_on_connection(self.bus, interface.name, 0, None, None)
        threading.Thread(target=GLib.MainLoop().run, daemon=True).start()

    def answer(self, _bus, _sender, _path, _interface, method, arguments, call):
        if method == "GetActive":
            call.return_value(self.variant("(b)", (self.locked,)))
        else:
            _app, _id, _icon, title, text, actions, _hints, _time = arguments.unpack()
            self.notifications.append((title, text, actions))
            call.return_value(self.variant("(u)", (len(self.notifications),)))

    def send(self, name, signal, types, *values):
        path = "/ScreenSaver" if name == "ScreenSaver" else "/org/freedesktop/Notifications"
        content = self.variant(types, values)
        self.bus.emit_signal(None, path, f"org.freedesktop.{name}", signal, content)

    def lock(self, locked):
        self.locked = locked
        self.send("ScreenSaver", "ActiveChanged", "(b)", locked)

    def expect_notification(self, number):
        wait_for(lambda: len(self.notifications) >= number, f"notification {number}")
        return self.notifications[number - 1]


def environment():
    return os.environ | {"XDG_DATA_DIRS": str(Path.home() / "system")}


def click(*links):
    """Open links like another app does. Returns once KDE has passed them on."""
    for process in [subprocess.Popen(["xdg-open", str(link)], env=environment()) for link in links]:
        assert process.wait(20) == 0, "xdg-open failed"


def started():
    return STARTED.read_text().splitlines() if STARTED.exists() else []


def expect(app, *links):
    """Wait until an app got these links, and nothing else happened."""
    expect_starts(*(f"{app} {link}" for link in links))


def expect_starts(*expected):
    wait_for(lambda: len(started()) >= len(expected), f"{expected}, not only {started()}")
    time.sleep(0.4)
    assert sorted(started()) == sorted(expected), f"expected {expected}, but got {started()}"
    STARTED.unlink()


def expect_nothing():
    time.sleep(1)
    assert not started(), f"Unexpected start of {started()}"


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--program", type=Path, default=PROGRAM)
    run_inside(parser.parse_args().program)

    plasma = Plasma()
    names = ["Work", "Study", "Travel", "Home"]
    desktop = Desktop(names)
    desktop.add_application("work-browser", "Work Browser", "firefox", BROWSER)
    desktop.add_application("study-browser", "Study Browser", "chromium", BROWSER)
    desktop.add_application("broken-browser", "Broken Browser", "konqueror", BROWSER)
    desktop.add_application("window-browser", "Window Browser", "firefox", BROWSER + NEW_WINDOW)
    desktop.add_application("old-browser", "Old Browser", "falkon", BROWSER)
    desktop.add_application("editor", "Editor", "kate", "MimeType=x-scheme-handler/vscode;\n")
    defaults = "".join(f"{name}=old-browser.desktop;\n" for name in BROWSER[9:].split(";")[:3])
    mime = Path.home() / ".config/kde-mimeapps.list"
    mime.write_text(f"[Default Applications]\n{defaults}")
    before = mime.read_text()
    places = {"work-browser": "Work", "study-browser": "Study", "editor": "Work"}
    for app, place in (places | {"window-browser": "Work"}).items():
        desktop.wayland.add_window(app, app, 600, 400)
        desktop.place({app: (place, 100, 100)})
    desktop.show_desktop("Work")
    desktop.save_settings(
        collections=[
            {"id": name.lower(), "name": name, "desktop": desktop.desktops[name]} for name in names
        ],
        active="work",
        shortcutsEnabled=True,
        apps={
            "work-browser.desktop": {"collections": ["work"]},
            "study-browser.desktop": {"collections": ["study"]},
            "broken-browser.desktop": {"collections": ["travel"]},
            "window-browser.desktop": {"collections": ["home"], "perCollection": True},
            "editor.desktop": {"collections": ["work"]},
        },
    )
    desktop.start_app()

    def step(text):
        print(text, flush=True)

    step("Turn on links")
    subprocess.run([SETUP, "links-enable", "web", "editor"], check=True)
    click("https://example.org/a?b=c%20d#e")
    expect("work-browser", "https://example.org/a?b=c%20d#e")

    step("Follow the desktop, even if another program changed it")
    desktop.show_desktop("Study")
    click("https://example.org/study")
    expect("study-browser", "https://example.org/study")
    assert desktop.current_desktop() == "Study"

    step("Open a web page on this computer")
    page = Path.home() / "Übung #1 100%.html"
    page.write_text("<h1>Page</h1>")
    click(page)
    expect("study-browser", page.as_uri())

    step("Open many links at once")
    links = [f"https://example.org/{number}" for number in range(12)]
    click(*links)
    expect("study-browser", *links)

    step("Keep a link while the screen is locked")
    plasma.lock(True)
    click("https://example.org/locked")
    expect_nothing()
    plasma.lock(False)
    expect("study-browser", "https://example.org/locked")

    step("Use the previous browser if the chosen one fails")
    desktop.show_desktop("Travel")
    click("https://example.org/broken")
    expect_starts("broken-browser https://example.org/broken", "old-browser https://example.org/broken")

    step("Keep a link that waits for its window, whatever else happens")
    desktop.show_desktop("Home")
    click("https://example.org/window")
    expect("window-browser", "new-window")
    desktop.use_shortcut("next")
    plasma.lock(True)
    expect_nothing()
    assert desktop.current_desktop() == "Home"
    plasma.lock(False)
    expect("window-browser", "new-window")
    desktop.wayland.add_window("window-browser", "new window", 600, 400)
    expect("window-browser", "https://example.org/window")
    wait_for(lambda: desktop.current_desktop() == "Work", "the next collection")

    step("Open files in the editor")
    desktop.show_desktop("Work")
    for file in ("main.rs:3", "my%20notes.md"):
        click(f"vscode://file/project/{file}")
        expect("editor", f"vscode://file/project/{file}")
    assert not plasma.notifications, f"Unexpected notification {plasma.notifications}"

    step("Ask before a link reaches an extension of the editor")
    sign_in = "vscode://publisher.extension/signed-in?code=1&state=2"
    click(sign_in)
    title, text, actions = plasma.expect_notification(1)
    assert actions == ["open", "Open"] and "code=1&amp;state=2" in text, (title, text, actions)
    expect_nothing()
    plasma.send("Notifications", "ActionInvoked", "(us)", 1, "open")
    expect("editor", sign_in)
    click(sign_in)
    plasma.expect_notification(2)
    plasma.send("Notifications", "NotificationClosed", "(uu)", 2, 2)
    expect_nothing()

    step("Open a waiting link before the app ends")
    plasma.lock(True)
    click("https://example.org/last")
    expect_nothing()
    desktop.stop_app()
    expect("work-browser", "https://example.org/last")
    plasma.lock(False)

    step("Start with a link")
    click("https://example.org/start")
    expect("work-browser", "https://example.org/start")

    step("Click links while the app ends")
    for number in range(5):
        end = subprocess.Popen(["desktop-collections", "--quit"])
        click(f"https://example.org/end/{number}")
        assert end.wait(10) == 0
        expect("work-browser", f"https://example.org/end/{number}")

    step("Open a link in a session without Wayland")
    desktop.tell_app("--quit")
    command = ["env", "-u", "WAYLAND_DISPLAY", "desktop-collections", "--route"]
    subprocess.run([*command, "https://example.org/alone"], env=environment(), check=True)
    expect("work-browser", "https://example.org/alone")

    step("Open a link even if KWin does not show the windows")
    for file in desktop.applications.glob("*DesktopCollections*.desktop"):
        lines = file.read_text().splitlines(keepends=True)
        file.write_text("".join(line for line in lines if "Wayland-Interfaces" not in line))
    # KWin looks for changes every 1.5 seconds.
    time.sleep(2)
    click("https://example.org/blind")
    expect("work-browser", "https://example.org/blind")
    desktop.tell_app("--quit")

    step("Give the links back")
    subprocess.run([SETUP, "links-disable"], check=True)
    assert mime.read_text() == before, mime.read_text()
    click("https://example.org/old", page)
    # Without this app in between, KDE passes the path.
    expect("old-browser", "https://example.org/old", page)

    desktop.close()
    print("All links arrived.")


if __name__ == "__main__":
    main()

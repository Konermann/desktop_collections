#!/usr/bin/env python3
"""The invented desktop behind the pictures in linux/docs/previews. Run capture_previews.sh.

Robin studies, works part time as a developer and has a life outside of both. One laptop, one monitor
and three collections, like in the pictures of the macOS version. Edit this file to change the story.
"""

import hashlib
import json
import math
from pathlib import Path
import random
import struct
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
from virtual_desktop import OUTPUT, SETUP, Desktop, run_inside, write

WIDTH, HEIGHT, SCALE = 1280, 800, 2
COLLECTIONS = ["Work", "Study", "Personal"]
SALT = "00000000-0000-4000-8000-000000000000"

# Id: name, icons (the first one that this computer has), collections, how often it was used, options.
APPS = {
    "org.mozilla.firefox": ("Firefox", "firefox internet-web-browser", ["Work"], 90, {}),
    "org.kde.kate": ("Kate", "kate", ["Work"], 64, {}),
    "org.kde.kmail2": ("KMail", "kmail", ["Work"], 30, {}),
    "org.kde.konsole": ("Konsole", "utilities-terminal", ["Work"], 44, {}),
    # For meetings and for seminars.
    "libreoffice-impress": (
        "LibreOffice Impress", "libreoffice-impress stage", ["Work", "Study"], 5, {}
    ),
    "libreoffice-writer": ("LibreOffice Writer", "libreoffice-writer words", ["Study"], 38, {}),
    "org.kde.okular": ("Okular", "okular", ["Study"], 40, {}),
    "org.kde.neochat": ("NeoChat", "org.kde.neochat", ["Personal"], 36, {}),
    "org.kde.gwenview": ("Gwenview", "gwenview", ["Personal"], 14, {}),
    "steam": ("Steam", "steam applications-games", ["Personal"], 12, {}),
    "org.kde.dolphin": ("Dolphin", "system-file-manager", [], 52, {"quick": True}),
    "org.kde.elisa": ("Elisa", "elisa", ["Personal"], 28, {"quick": True}),
    "org.kde.korganizer": ("Calendar", "korganizer office-calendar", [], 9, {"quick": True}),
    "org.kde.kcalc": ("KCalc", "accessories-calculator", [], 3, {"searchOnly": True}),
    "systemsettings": (
        "System Settings", "systemsettings preferences-system", [], 2, {"searchOnly": True}
    ),
}

# What the desktop files say. Browsers and file managers have a window in each collection.
KINDS = {
    "org.mozilla.firefox": (
        "Categories=Network;WebBrowser;\nMimeType=x-scheme-handler/http;x-scheme-handler/https;\n"
    ),
    "org.kde.dolphin": "Categories=System;FileManager;\n",
}

# App, title, collection, position and size. The second screen starts at x = WIDTH.
WINDOWS = [
    ("org.kde.okular", "Chapter 4.pdf", "Study", WIDTH + 80, 60, 700, 620),
    ("libreoffice-writer", "Thesis.odt", "Study", 90, 60, 760, 620),
    # Left on the Study desktop by accident: red in Work, green in Study.
    ("org.kde.kate", "checkout.py", "Study", 520, 150, 700, 560),
    ("org.kde.gwenview", "Lake trip", "Personal", WIDTH + 120, 90, 760, 560),
    ("org.kde.elisa", "Elisa", "Personal", WIDTH + 620, 200, 560, 480),
    ("org.kde.dolphin", "Photos", "Personal", 120, 90, 700, 480),
    ("org.kde.kmail2", "Inbox", "Work", WIDTH + 60, 50, 860, 600),
    ("org.kde.konsole", "shop : cargo run", "Work", WIDTH + 560, 300, 640, 420),
    ("org.kde.dolphin", "Projects", "Work", 30, 390, 560, 350),
    # A private chat on the Work desktop: green in Work, red in Personal.
    ("org.kde.neochat", "Climbing group", "Work", 850, 250, 400, 480),
    ("org.mozilla.firefox", "Sprint board", "Work", 150, 40, 960, 600),
]


def fingerprint(name):
    """What the app calls an app or a collection in the files about its use."""
    return hashlib.sha256(f"{SALT}{name}".encode()).hexdigest()


def remember_days(count):
    """Robin works in the morning and studies in the afternoon. The rest is for the evening and the weekend."""
    numbers = random.Random(42)
    now = int(time.time() + time.localtime().tm_gmtoff) // 3600
    lines, last = [], None
    for hour in range((now // 24 - count + 1) * 24, now + 1):
        # The year 1970 started on a Thursday.
        is_weekend = (hour // 24 + 3) % 7 >= 5
        chances = {
            "Work": 0.92 if 9 <= hour % 24 <= 13 and not is_weekend else 0,
            "Study": 0.7 if 14 <= hour % 24 <= 18 and not is_weekend else 0.1,
            "Personal": 0.55 if 19 <= hour % 24 <= 22 else 0.3 if is_weekend else 0,
        }
        collection = next((name for name, chance in chances.items() if numbers.random() < chance), None)
        if not collection or not 9 <= hour % 24 <= 22:
            continue
        uses = {
            app: uses
            for app, (_, _, collections, uses, options) in APPS.items()
            if collection in collections or "quick" in options
        }
        for _ in range(numbers.randint(2, 9)):
            others = [app for app in uses if (app, collection) != last]
            app = numbers.choices(others, [uses[other] for other in others])[0]
            names = f"{app}.desktop", collection, f"{last[0]}.desktop" if last else "", last[1] if last else ""
            keys = [fingerprint(name)[:12] if name else "-" for name in names]
            lines.append("\t".join([str(hour), *keys]) + "\n")
            last = app, collection
    return "".join(lines)


class Canvas:
    def __init__(self, width, height, color):
        self.width, self.height = width, height
        self.rows = [bytearray(self.pixel(color) * width * SCALE) for _ in range(height * SCALE)]

    @staticmethod
    def pixel(color):
        return struct.pack("=I", 0xFF000000 | color)

    def box(self, x, y, width, height, color):
        left, right = max(int(x * SCALE), 0), min(int((x + width) * SCALE), self.width * SCALE)
        if right > left:
            line = self.pixel(color) * (right - left)
            for row in self.rows[max(int(y * SCALE), 0) : int((y + height) * SCALE)]:
                row[left * 4 : right * 4] = line

    def text(self, x, y, width, color, lines=1, gap=18):
        """Bars that look like lines of text."""
        for line in range(lines):
            self.box(x, y + line * gap, width * (1 - 0.13 * (line * 7 % 5)), 6, color)


def mix(first, second, part):
    channels = [(first >> shift & 255, second >> shift & 255) for shift in (16, 8, 0)]
    red, green, blue = (round(a + (b - a) * part) for a, b in channels)
    return red << 16 | green << 8 | blue


def wallpaper(dark):
    """Hills in front of an evening or a morning sky."""
    sky = [0x141C3A, 0x54508F, 0xE79A86] if dark else [0x8FC4EE, 0xD5E8F5, 0xFBE7D3]
    hills = [0x5D5690, 0x3E4480, 0x272F61, 0x151C40] if dark else [0xA9C9D6, 0x84B3B9, 0x5F9A97, 0x3F7D78]
    rows = []
    for y in range(HEIGHT):
        part = min(y / HEIGHT / 0.72, 1) * 2
        color = mix(sky[int(part)], sky[min(int(part) + 1, 2)], part % 1) if part < 2 else sky[2]
        rows.append(bytearray(Canvas.pixel(color) * WIDTH))
    for number, color in enumerate(hills):
        pixel = Canvas.pixel(color)
        for x in range(WIDTH):
            slope = math.sin(x / (210 - 30 * number) + number * 2.1) + 0.5 * math.sin(x / 77 + number)
            edge = HEIGHT * (0.56 + 0.12 * number) - slope * (46 - 8 * number)
            top, part = math.ceil(edge), math.ceil(edge) - edge
            # The highest pixel is partly sky, which makes the edge smooth.
            behind = int.from_bytes(rows[top - 1][x * 4 : x * 4 + 3], "little")
            rows[top - 1][x * 4 : x * 4 + 4] = Canvas.pixel(mix(behind, color, part))
            for y in range(top, HEIGHT if number == 3 else min(top + 170, HEIGHT)):
                rows[y][x * 4 : x * 4 + 4] = pixel
    return rows


def picture(app, width, height, dark):
    """What a window shows, drawn with a few boxes."""
    paper, ink, line, bar = (
        (0x1B1E22, 0x8B929C, 0x31363D, 0x292D33) if dark else (0xFFFFFF, 0x9AA1AB, 0xE3E6EA, 0xEDEFF2)
    )
    accent = 0x3DAEE9
    canvas = Canvas(width, height, paper)
    box, text = canvas.box, canvas.text
    match app:
        case "org.mozilla.firefox":
            box(0, 0, width, 44, bar)
            box(120, 10, width - 240, 24, paper)
            for column, color in enumerate((0x4D8DFF, 0xF0A23B, 0x46B881)):
                left = 24 + column * (width - 30) / 3
                text(left, 66, 90, ink)
                for card in range(5 - column):
                    box(left, 88 + card * 92, (width - 90) / 3, 80, line)
                    box(left, 88 + card * 92, 4, 80, color)
                    text(left + 18, 104 + card * 92, 190, ink, 3)
        case "org.kde.kate" | "org.kde.konsole":
            for number in range(height // 20):
                left = 24 + 22 * (number * 5 % 4)
                for part, color in enumerate((0xC678DD, 0x61AFEF, 0x98C379)):
                    size = 40 + (number * 37 + part * 53) % 90
                    box(left, 16 + number * 20, size, 7, color if (number + part) % 3 else ink)
                    left += size + 12
        case "org.kde.neochat":
            for number in range(height // 62):
                mine = number % 3 == 2
                left = width - 236 if mine else 20
                box(left, 16 + number * 62, 216, 48, accent if mine else line)
                text(left + 14, 28 + number * 62, 180, 0xFFFFFF if mine else ink, 2)
        case "org.kde.dolphin":
            box(0, 0, 140, height, bar)
            text(18, 24, 90, ink, 8, 30)
            for number in range(12):
                left, top = 172 + number % 4 * 96, 28 + number // 4 * 104
                box(left, top, 26, 8, accent)
                box(left, top + 6, 60, 42, accent)
                text(left, top + 60, 60, ink)
        case "org.kde.kmail2" | "org.kde.elisa":
            box(0, 0, width * 0.38, height, bar)
            for number in range(height // 56):
                box(16, 16 + number * 56, 34, 34, mix(accent, 0xE77FB3, number * 3 % 5 / 5))
                text(62, 22 + number * 56, width * 0.38 - 84, ink, 2)
            text(width * 0.38 + 30, 40, width * 0.5, ink, (height - 60) // 24, 24)
        case "org.kde.gwenview":
            for y in range(height):
                box(0, y, width, 1, mix(0x5BA7D9, 0xF6D8B0, y / height))
            for number, color in enumerate((0x6C8FA8, 0x46728A, 0x2B5567)):
                for x in range(0, width, 2):
                    top = height * (0.45 + number * 0.16) - 40 * math.sin(x / (90 + number * 40) + number)
                    box(x, top, 2, height, color)
        case _:
            box(0, 0, width, height, line)
            box(width * 0.14, 24, width * 0.72, height, 0xFAFAFA)
            text(width * 0.22, 64, width * 0.34, 0x4A5160)
            text(width * 0.22, 100, width * 0.56, 0xB3B9C2, (height - 100) // 22, 22)
    return canvas.rows


def icon(names):
    folders = [Path("/usr/share/icons") / theme for theme in ("hicolor", "breeze")]
    for name in names.split():
        for folder in folders:
            if any(folder.glob(f"*/*/{name}.*")) or any(folder.glob(f"*/{name}.*")):
                return name
    return names.split()[-1]


def prepare(dark):
    desktop = Desktop(COLLECTIONS, WIDTH, HEIGHT, SCALE, screens=2, dark=dark)
    hills = wallpaper(dark)
    for screen in range(2):
        desktop.wayland.add_background(hills, (WIDTH, HEIGHT), screen)
    for identifier, (name, icons, *_) in APPS.items():
        desktop.add_application(identifier, name, icon(icons), KINDS.get(identifier, ""))
    for app, title, collection, x, y, width, height in WINDOWS:
        desktop.wayland.add_window(app, title, width, height, picture(app, width, height, dark))
        desktop.place({title: (collection, x, y)})
    desktop.show_desktop("Work")
    desktop.wayland.move_pointer(WIDTH // 2, HEIGHT - 12)

    desktop.save_settings(
        collections=[
            {"id": name, "name": name, "desktop": desktop.desktops[name]} for name in COLLECTIONS
        ],
        active="Work",
        apps={
            f"{identifier}.desktop": {"collections": collections, **options}
            for identifier, (_, _, collections, _, options) in APPS.items()
        },
        shortcutsEnabled=True,
        appearance="system",
    )
    counts = {fingerprint(f"{app}.desktop"): uses for app, (_, _, _, uses, _) in APPS.items()}
    state = Path.home() / ".local/state/desktop-collections"
    write(state / "usage.json", json.dumps({"salt": SALT, "counts": counts}))
    write(state / "activity.tsv", remember_days(120))
    desktop.start_app()
    return desktop


def main():
    output, theme = sys.argv[1:]
    run_inside(output=output)
    dark = theme == "dark"
    desktop = prepare(dark)
    wayland = desktop.wayland

    def press(*keys):
        """Press one key after the other. "Shift+Tab" is one press."""
        for key in keys:
            wayland.press(*key.split("+"))
            wayland.handle_events(0.06)

    def capture(name, *options):
        wayland.handle_events(0.5)
        desktop.capture(OUTPUT / f"{name}.png", *options)

    press("Meta+Tab")
    desktop.expect("gpui first_frame_us")
    if not dark:
        capture("overlay-light", "--current")
        return desktop.close()
    capture("overlay-collection", "--current")
    press("f", "i")
    capture("overlay-search", "--current")
    press("Escape")

    # Links open in the apps of the collection. Nobody has put this editor into one.
    editor = "MimeType=x-scheme-handler/vscodium;\n"
    desktop.add_application("codium", "VSCodium", "accessories-text-editor", editor)
    subprocess.run([SETUP, "links-enable", "web", "editor"], check=True)
    desktop.tell_app("--settings")
    time.sleep(1)

    def resize_settings(height):
        desktop.script(
            "const settings = workspace.activeWindow, frame = settings.frameGeometry;\n"
            "const content = settings.clientGeometry;\n"
            "settings.frameGeometry = {x: 100, y: 0, width: 1060 + frame.width - content.width,\n"
            f"    height: {height} + frame.height - content.height}};\n"
        )

    def capture_settings(name):
        # A move of the pointer hides the frame that shows where the keyboard is.
        for y in (450, 500):
            wayland.move_pointer(180, y)
        capture(f"settings-{name}", "--activewindow")

    # As large as in the pictures of the Mac.
    resize_settings(800)
    # The list of pages has the focus first, and Tab goes on with the page.
    press("Down", "Down", "Down")
    capture_settings("shortcuts")
    # KWin has the keys for the settings. "Reassign", the last control of the page, takes them. Then
    # this button is gone, and the way starts with the list again.
    press("Shift+Tab", "Return")
    wayland.handle_events(0.5)
    press("Tab", "Up", "Up")
    capture_settings("switcher")
    press("Up")
    capture_settings("collections")
    # The last 30 days.
    press(*["Down"] * 6, "Tab", "Tab", "Return")
    resize_settings(1080)
    capture_settings("activity")
    return desktop.close()


if __name__ == "__main__":
    main()

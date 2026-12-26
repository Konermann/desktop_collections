#!/usr/bin/env python3
"""Measure how long the switcher keeps you waiting, and print the result as JSON.

    python3 linux/scripts/benchmark.py [--program PATH]

It uses a private KDE desktop, so your session does not change. Takes about a minute.
Every time is from the key press until the app has drawn the new picture.
"""

import argparse
import json
from pathlib import Path
import re
import statistics
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
from virtual_desktop import PROGRAM, Desktop, run_inside

SETUP = "9 collections, 40 apps, 90 windows, 2 displays"
RUNS = 150
WARM_UP = 10
# KDE has icons for these apps, installed or not.
APPS = """
akregator ark artikulate blinken cantor digikam elisa falkon filelight gwenview juk k3b kalgebra
kalzium kamoso kanagram kate kblocks kbruch kcachegrind kcalc kdenlive kdevelop kdiff3 kget khangman
kig kile kmail kmplot kolourpaint kompare konversation kstars ktorrent ktouch minuet okteta okular rocs
""".split()


def prepare():
    names = [f"Collection {number}" for number in range(1, 10)]
    desktop = Desktop(names, width=1728, height=1080, screens=2)
    for app in APPS:
        desktop.add_application(f"org.example.{app}", app.capitalize(), app)
    places = {}
    titles = []
    for index, app in enumerate(APPS[:30]):
        for number in range(3):
            title = f"{app.capitalize()} document {number + 1}"
            titles.append(desktop.wayland.add_window(f"org.example.{app}", title, 320, 200))
            screen = (index + number) % 2
            places[title] = names[(index * 5 + number * 7) % 9], screen * 1728 + index * 40, 100
    desktop.place(places)
    desktop.show_desktop(names[1])

    collections = [
        {"id": f"c{index}", "name": name, "desktop": desktop.desktops[name]}
        for index, name in enumerate(names)
    ]
    apps = {
        f"org.example.{app}.desktop": {
            "collections": [f"c{row}" for row in range(9) if (index - row * 4) % 40 < 10],
            "quick": index < 8,
            "searchOnly": index >= 36,
        }
        for index, app in enumerate(APPS)
    }
    desktop.save_settings(collections=collections, active="c1", apps=apps, shortcutsEnabled=True)
    desktop.start_app()
    return desktop, titles


def machine(desktop):
    def find(pattern, text):
        found = re.search(pattern, text, re.MULTILINE)
        return found[1].strip() if found else "unknown"

    version = subprocess.run(["kwin_wayland", "--version"], capture_output=True, text=True).stdout
    return ", ".join(
        [
            find(r"^model name\s*: (.*?)(?: \d+-Core Processor)?$", Path("/proc/cpuinfo").read_text()),
            desktop.graphics,
            find(r'^PRETTY_NAME="?(.*?)(?: \(.*\))?"?$', Path("/etc/os-release").read_text()),
            f"Plasma {find(r'([\d.]+)', version)}",
        ]
    )


def measure(desktop, identifier, label, step, line="gpui highlight_us", runs=RUNS, rest=0.02):
    """Time a step many times. A step gets its number and returns the keys to press."""
    times = []
    for run in range(WARM_UP + runs):
        # Let the desktop come to rest, so that one run does not slow down the next.
        time.sleep(0.02)
        keys = step(run)
        time.sleep(rest)
        desktop.forget_lines()
        started = time.perf_counter()
        desktop.wayland.press(*keys)
        desktop.expect(line)
        times.append((desktop.line_time - started) * 1000)
    return result(identifier, label, times[WARM_UP:])


def result(identifier, label, times):
    percentiles = statistics.quantiles(times, n=20)
    return {
        "id": identifier,
        "label": label,
        "median_ms": round(statistics.median(times), 2),
        "p95_ms": round(percentiles[-1], 2),
        "runs": len(times),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--program", type=Path, default=PROGRAM)
    run_inside(parser.parse_args().program)

    desktop, titles = prepare()
    press = desktop.wayland.press

    def close(_):
        press("Escape")
        return "Meta", "Tab"

    def type_letter(run):
        # Three letters, then start again.
        if run % 3 == 0 and run:
            for _ in range(3):
                press("Backspace")
        return ["k", "a", "l"][run % 3]

    metrics = [
        measure(desktop, "open", "Open the switcher", close, "gpui first_frame_us", RUNS // 2, 0.3)
    ]
    metrics.append(measure(desktop, "next_app", "Select the next app", lambda _: ["Tab"]))
    metrics.append(measure(desktop, "next_collection", "Show the next collection", lambda _: ["Down"]))
    metrics.append(measure(desktop, "search", "Type a search letter", type_letter))

    times = []
    for run in range(RUNS):
        desktop.forget_lines()
        titles[run % len(titles)](f"Changed document {run}")
        times.append(int(desktop.expect(r"dc rebuild_us (\d+)")[1]) / 1000)
    metrics.append(result("rebuild", "Update all lists after a window changed", times))

    print(json.dumps({"machine": machine(desktop), "setup": SETUP, "metrics": metrics}, indent=2))
    desktop.close()


if __name__ == "__main__":
    main()

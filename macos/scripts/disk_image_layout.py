#!/usr/bin/env python3
"""Arrange the window of a mounted disk image: its size, its background and the places of its icons.

The Finder reads all of it from the file .DS_Store and shows nothing else, so no window has to open for
this. create_disk_image.sh calls this script.
"""

import os
from pathlib import Path
import plistlib
import struct
import sys

# The top left corner of the window, and its size with the title bar.
WINDOW = "{{240, 160}, {660, 440}}"
ICON_SIZE = 112
# The middle of each icon. macos/Tools/Screenshots/DiskImageScene.swift draws the bubbles around them.
ICONS = {"Desktop Collections.app": (176, 196), "Applications": (484, 196)}
# Some people let the Finder show hidden files. These are below the window then, and not on its text.
HIDDEN = {".background": (130, 640), ".DS_Store": (260, 640), ".VolumeIcon.icns": (390, 640), ".fseventsd": (520, 640)}
BACKGROUND = ".background/window.tiff"
# The Finder counts seconds since 1904.
EPOCH = 2_082_844_800


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: disk_image_layout.py <mounted disk image>")
    volume = Path(sys.argv[1])
    window = {
        "ContainerShowSidebar": False,
        "PreviewPaneVisibility": False,
        "ShowPathbar": False,
        "ShowSidebar": False,
        "ShowStatusBar": False,
        "ShowTabView": False,
        "ShowToolbar": False,
        "SidebarWidth": 0,
        "WindowBounds": WINDOW,
    }
    icons = {
        "arrangeBy": "none",
        # The Finder ignores the picture if there is no color.
        "backgroundColorBlue": 1.0,
        "backgroundColorGreen": 1.0,
        "backgroundColorRed": 1.0,
        "backgroundImageAlias": alias(volume, BACKGROUND),
        "backgroundType": 2,
        "gridOffsetX": 0.0,
        "gridOffsetY": 0.0,
        "gridSpacing": 100.0,
        "iconSize": float(ICON_SIZE),
        "labelOnBottom": True,
        "showIconPreview": False,
        "showItemInfo": False,
        "textSize": 13.0,
        "viewOptionsVersion": 1,
    }
    records = [
        record(".", b"bwsp", b"blob", blob(plistlib.dumps(window, fmt=plistlib.FMT_BINARY))),
        record(".", b"icvp", b"blob", blob(plistlib.dumps(icons, fmt=plistlib.FMT_BINARY))),
        record(".", b"vSrn", b"long", struct.pack(">I", 1)),
        record(".", b"vstl", b"type", b"icnv"),
    ]
    for name in ICONS:
        if not os.path.lexists(volume / name):
            sys.exit(f"error: {name} is missing in {volume}")
    for name, (x, y) in sorted((ICONS | HIDDEN).items(), key=lambda icon: icon[0].lower()):
        records.append(record(name, b"Iloc", b"blob", blob(struct.pack(">IIIHH", x, y, 0xFFFFFFFF, 0xFFFF, 0))))
    (volume / ".DS_Store").write_bytes(store(records))


def record(name, key, kind, data):
    text = name.encode("utf-16-be")
    return struct.pack(">I", len(text) // 2) + text + key + kind + data


def blob(data):
    return struct.pack(">I", len(data)) + data


def store(records):
    """Pack records, sorted by name and key, into a file with a tree of one page.

    All blocks have a power of two as size and start at a multiple of it. An address is the start of a
    block plus this power. Lists of the free blocks tell the Finder where it could add more.
    """
    page = struct.pack(">II", 0, len(records)) + b"".join(records)
    if len(page) > 4096:
        sys.exit("error: the layout of the disk image needs more than one page.")
    tree = struct.pack(">5I", 2, 0, len(records), 1, 4096)
    addresses = [2048 | 11, 32 | 5, 4096 | 12]
    index = struct.pack(">II", len(addresses), 0) + struct.pack(">256I", *addresses, *[0] * 253)
    index += struct.pack(">IB4sI", 1, 4, b"DSDB", 1)
    used = {0, 1, 2, 3, 4, 5, 11, 12, 31}
    for power in range(32):
        index += struct.pack(">I", 0) if power in used else struct.pack(">II", 1, 1 << power)
    header = struct.pack(">I4s4I12x", 1, b"Bud1", 2048, 2048, 2048, addresses[2])
    blocks = header[4:].ljust(32, b"\0") + tree.ljust(2016, b"\0") + index.ljust(2048, b"\0") + page.ljust(4096, b"\0")
    return header[:4] + blocks


def alias(volume, name):
    """Point to a file on the volume, in the format of the classic Mac OS that the Finder still uses for backgrounds."""
    file = volume / name
    title = "Desktop Collections"
    parts = name.split("/")
    folders = [(volume / Path(*parts[:end])).stat().st_ino for end in range(len(parts) - 1, 0, -1)]

    def text(value, size):
        return bytes([len(value)]) + value.encode("ascii").ljust(size - 1, b"\0")

    def wide(value):
        return struct.pack(">H", len(value)) + value.encode("utf-16-be")

    result = struct.pack(">2H", 2, 0) + text(title, 28)
    result += struct.pack(">I2sHI", born(volume), b"H+", 5, folders[0]) + text(parts[-1], 64)
    result += struct.pack(">II8xhhIH10x", file.stat().st_ino, born(file), -1, -1, 0, 0)
    for tag, value in (
        (0, parts[-2].encode("ascii")),
        (1, struct.pack(f">{len(folders)}I", *folders)),
        (2, ":".join([title, *parts]).encode("ascii")),
        (14, wide(parts[-1])),
        (15, wide(title)),
        (18, f"/{name}".encode("ascii")),
        (19, f"/Volumes/{title}".encode("ascii")),
    ):
        result += struct.pack(">HH", tag, len(value)) + value + b"\0" * (len(value) % 2)
    result += struct.pack(">HH", 0xFFFF, 0)
    return struct.pack(">4xH", len(result) + 6) + result


def born(file):
    return int(file.stat().st_birthtime) + EPOCH


if __name__ == "__main__":
    main()

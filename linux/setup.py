#!/usr/bin/env python3
"""Install or enable Desktop Collections for the current XDG user."""

import argparse
import configparser
import fcntl
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

APP_ID = "io.github.Konermann.DesktopCollections"
APP_FILE = APP_ID + ".desktop"
LINK_FILE = APP_ID + ".LinkHandler.desktop"
MARKER = "X-Desktop-Collections-Managed=true"
GROUP = "[Default Applications]"
SCHEMES = {
    "web": ("http", "https"),
    "editor": ("vscode", "vscodium", "cursor"),
    "application": ("desktop-collections",),
}

DATA = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
DIRECTORY = CONFIG / "desktop-collections"
BINARY = DATA / "desktop-collections/bin/desktop-collections"
MENU = DATA / "applications" / APP_FILE
HANDLER = DATA / "applications" / LINK_FILE
AUTOSTART = CONFIG / "autostart" / APP_FILE
MIME = CONFIG / "kde-mimeapps.list"
STATE = DIRECTORY / "links-state.json"


def atomic_write(path, data, mode=0o600):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as handle:
        temporary = Path(handle.name)
        try:
            os.fchmod(handle.fileno(), mode)
            handle.write(data)
            handle.flush()
            os.replace(temporary, path)
        finally:
            temporary.unlink(missing_ok=True)


def read(path):
    return path.read_text(encoding="utf-8") if path.exists() else ""


def quote_exec(path):
    value = str(path).replace("%", "%%")
    if any(ord(character) < 32 for character in value):
        raise ValueError("The install path contains a control character.")
    if re.fullmatch(r"[a-zA-Z0-9_./+@-]+", value):
        return value
    # Desktop entry value escaping precedes the Exec argument's quoting rules.
    value = re.sub(r'([\\"$`])', r"\\\1", value).replace("\\", "\\\\")
    return '"' + value + '"'


def launcher(name, command, extra=""):
    return (
        "[Desktop Entry]\nType=Application\n"
        f"Name={name}\nExec={quote_exec(BINARY)} {command}\n"
        f"Icon=preferences-desktop-virtual\n{MARKER}\n{extra}"
    ).encode()


def managed_write(path, contents):
    if path.exists() and MARKER not in read(path).splitlines():
        raise ValueError(f"{path} already belongs to another installation.")
    atomic_write(path, contents, 0o644)


def remove_managed(path):
    if path.exists() and MARKER in read(path).splitlines():
        path.unlink()


def install(binary):
    if not binary.is_file() or not os.access(binary, os.X_OK):
        raise ValueError(f"Build the executable first. Missing executable {binary}.")
    if BINARY.exists() and not owned_launcher(MENU):
        raise ValueError(f"A file already exists at {BINARY}.")
    if MENU.exists() and not owned_launcher(MENU):
        raise ValueError(f"{MENU} already belongs to another installation.")
    atomic_write(BINARY, binary.read_bytes(), 0o755)
    managed_write(MENU, launcher("Desktop Collections", "--settings", "Categories=Utility;\n"))
    print(f"Installed {BINARY}")


def owned_launcher(path):
    return path.exists() and MARKER in read(path).splitlines()


def run_app(*flags):
    if not BINARY.exists():
        raise ValueError("Install Desktop Collections first.")
    subprocess.run([str(BINARY), *flags], check=True, timeout=25)


def current_handler(scheme):
    result = subprocess.run(["xdg-mime", "query", "default", "x-scheme-handler/" + scheme],
                            capture_output=True, text=True, timeout=10)
    handler = result.stdout.strip()
    return handler if re.fullmatch(r"[a-zA-Z0-9._+@-]+\.desktop", handler) else ""


def mime_values(text):
    parser = configparser.ConfigParser(interpolation=None, strict=False)
    parser.optionxform = str
    parser.read_string(text)
    return dict(parser["Default Applications"]) if parser.has_section("Default Applications") else {}


def edit_mime(text, edits, erase_empty_group=False):
    lines = text.splitlines(keepends=True)
    start = next((i for i, line in enumerate(lines) if line.strip() == GROUP), len(lines))
    if start == len(lines):
        if not any(value is not None for value in edits.values()):
            return text
        if lines and not lines[-1].endswith("\n"):
            lines[-1] += "\n"
        lines.append(GROUP + "\n")
    end = next((i for i in range(start + 1, len(lines)) if lines[i].lstrip().startswith("[")), len(lines))
    pending = dict(edits)
    group = []
    for line in lines[start + 1:end]:
        key = line.partition("=")[0].strip()
        if key not in edits:
            group.append(line)
        elif key in pending and pending[key] is not None:
            group.append(f"{key}={pending[key]}\n")
        pending.pop(key, None)
    for key, value in pending.items():
        if value is not None:
            group.append(f"{key}={value}\n")
    section = [] if erase_empty_group and not group else [lines[start], *group]
    return "".join(lines[:start] + section + lines[end:])


def write_mime(text, file_existed=True):
    if not text and not file_existed:
        MIME.unlink(missing_ok=True)
    else:
        mode = MIME.stat().st_mode & 0o777 if MIME.exists() else 0o600
        atomic_write(MIME, text.encode(), mode)


def load_state():
    return json.loads(read(STATE)) if STATE.exists() else {
        "previous": {}, "fallbacks": {}, "fileExisted": MIME.exists(),
        "groupExisted": GROUP in read(MIME).splitlines(),
    }


def links_enable(groups):
    if not owned_launcher(MENU):
        raise ValueError("Install Desktop Collections first.")
    schemes = [scheme for group in groups for scheme in SCHEMES[group]]
    original = read(MIME)
    configured = mime_values(original)
    state = load_state()
    for scheme in schemes:
        key = "x-scheme-handler/" + scheme
        if scheme not in state["previous"] or configured.get(key) != LINK_FILE + ";":
            previous = current_handler(scheme)
            state["previous"][scheme] = configured.get(key)
            state["fallbacks"][scheme] = "" if previous == LINK_FILE else previous

    advertised = "".join(f"x-scheme-handler/{scheme};" for scheme in state["previous"])
    managed_write(HANDLER, launcher("Desktop Collections Link Router", "--route %u",
                                   f"NoDisplay=true\nMimeType={advertised}\n"))
    atomic_write(STATE, json.dumps(state, indent=2).encode())
    edits = {"x-scheme-handler/" + scheme: LINK_FILE + ";" for scheme in schemes}
    write_mime(edit_mime(original, edits))
    print("Enabled link handlers for " + ", ".join(schemes))


def links_disable():
    if STATE.exists():
        state = load_state()
        original = read(MIME)
        configured = mime_values(original)
        restore = {}
        for scheme, previous in state["previous"].items():
            key = "x-scheme-handler/" + scheme
            if configured.get(key) == LINK_FILE + ";":
                restore[key] = previous
        if restore:
            write_mime(edit_mime(original, restore, not state["groupExisted"]), state["fileExisted"])
        STATE.unlink()
    remove_managed(HANDLER)


def uninstall():
    links_disable()
    remove_managed(AUTOSTART)
    if BINARY.exists() and owned_launcher(MENU):
        run_app("--disable-shortcuts")
        run_app("--quit")
        BINARY.unlink()
    remove_managed(MENU)
    print(f"Uninstalled Desktop Collections. Local settings are in {DIRECTORY}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("install").add_argument("binary", type=Path)
    commands.add_parser("uninstall")
    commands.add_parser("shortcuts").add_argument("state", choices=("on", "off"))
    commands.add_parser("autostart").add_argument("state", choices=("on", "off"))
    commands.add_parser("links-enable").add_argument("groups", nargs="+", choices=SCHEMES)
    commands.add_parser("links-disable")
    args = parser.parse_args()
    DIRECTORY.mkdir(parents=True, exist_ok=True, mode=0o700)
    try:
        with (DIRECTORY / "setup.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            match args.command:
                case "install":
                    install(args.binary)
                case "uninstall":
                    uninstall()
                case "shortcuts":
                    if args.state == "on":
                        if not owned_launcher(MENU):
                            raise ValueError("Install Desktop Collections first.")
                        subprocess.Popen([str(BINARY), "--daemon", "--enable-shortcuts"],
                                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                         stderr=subprocess.DEVNULL, start_new_session=True)
                    else:
                        run_app("--disable-shortcuts")
                case "autostart":
                    if args.state == "on":
                        if not owned_launcher(MENU):
                            raise ValueError("Install Desktop Collections first.")
                        managed_write(AUTOSTART, launcher("Desktop Collections", "--daemon", "OnlyShowIn=KDE;\n"))
                    else:
                        remove_managed(AUTOSTART)
                case "links-enable":
                    links_enable(args.groups)
                case "links-disable":
                    links_disable()
    except (ValueError, OSError, subprocess.SubprocessError, configparser.Error) as error:
        parser.exit(1, str(error) + "\n")


if __name__ == "__main__":
    main()

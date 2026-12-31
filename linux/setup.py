#!/usr/bin/env -S python3 -I
"""Install, configure, update, or remove Desktop Collections for the current user."""

import argparse
import configparser
from contextlib import contextmanager
import fcntl
import hashlib
import http.client
import json
import os
from pathlib import Path, PurePosixPath
import platform
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.error
import urllib.request
import uuid
import zlib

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
# Web pages on this computer. They belong to web links if the browser opened them before. Somebody may
# have chosen an editor for them.
PAGES = ("text/html", "application/xhtml+xml")


def folder_from(variable, default):
    """A folder of the XDG specification, which ignores relative paths."""
    value = os.environ.get(variable, "")
    return Path(value) if os.path.isabs(value) else Path.home() / default


DATA = folder_from("XDG_DATA_HOME", ".local/share")
CONFIG = folder_from("XDG_CONFIG_HOME", ".config")
STATE = folder_from("XDG_STATE_HOME", ".local/state") / "desktop-collections"
SETTINGS = CONFIG / "desktop-collections"

BINARY = Path.home() / ".local/bin/desktop-collections"
HELPER = BINARY.with_name("desktop-collections-setup")
ICON = DATA / f"icons/hicolor/scalable/apps/{APP_ID}.svg"
MENU = DATA / "applications" / APP_FILE
HANDLER = DATA / "applications" / LINK_FILE
AUTOSTART = CONFIG / "autostart" / APP_FILE
MIME = CONFIG / "kde-mimeapps.list"
SERVICE = CONFIG / "systemd/user/desktop-collections-update.service"
TIMER = SERVICE.with_suffix(".timer")
LINKS = STATE / "links-state.json"
AVAILABLE = STATE / "available-version"
LOCK = STATE / "setup.lock"

# Where versions before 0.2 kept their files.
OLD_PROGRAMS = DATA / "desktop-collections/bin"
OLD_NAMES = ("", "-qt", "-gpui", "-platform", "-setup")
OLD_LINKS = SETTINGS / LINKS.name
OLD_LOCK = SETTINGS / LOCK.name

REPOSITORY = "Konermann/desktop_collections"
RELEASES = f"https://api.github.com/repos/{REPOSITORY}/releases?per_page=100"
DOWNLOADS = f"https://github.com/{REPOSITORY}/releases/download"
MEGABYTE = 1 << 20
MAX_ANSWER = 8 * MEGABYTE
MAX_ARCHIVE = 100 * MEGABYTE
MAX_UNPACKED = 400 * MEGABYTE
MAX_DOWNLOAD_SECONDS = 900


def say(text):
    """Print a message. The app that reads it may have ended for a restart."""
    try:
        print(text, flush=True)
    except BrokenPipeError:
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())


# Files


def write_files(files, before=None):
    """Replace all files, given as {path: (data, mode)}, or none of them.

    `before` runs when the new contents are complete on the disk.
    """
    ready = []
    try:
        for path, (data, mode) in files.items():
            path.parent.mkdir(parents=True, exist_ok=True)
            with tempfile.NamedTemporaryFile(dir=path.parent, prefix=".", delete=False) as handle:
                ready.append((Path(handle.name), path))
                os.fchmod(handle.fileno(), mode)
                handle.write(data)
                handle.flush()
                os.fsync(handle.fileno())
        if before:
            before()
        for temporary, path in ready:
            os.replace(temporary, path)
    finally:
        for temporary, _ in ready:
            temporary.unlink(missing_ok=True)


def read(path):
    """The text of a file. Other bytes in it survive reading and writing."""
    try:
        return path.read_text(encoding="utf-8", errors="surrogateescape")
    except FileNotFoundError:
        return ""


def is_ours(path):
    return MARKER in read(path).splitlines()


def check_replaceable(path):
    if (path.exists() or path.is_symlink()) and not is_ours(path):
        raise ValueError(f"{path} belongs to something else. Move it away and try again.")


def remove_ours(path):
    if is_ours(path):
        path.unlink()


def remove_empty(*folders):
    for folder in folders:
        try:
            folder.rmdir()
        except OSError:
            pass


@contextmanager
def only_one():
    """Let one setup command after the other change files."""
    while True:
        STATE.mkdir(parents=True, exist_ok=True, mode=0o700)
        with LOCK.open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            try:
                current = os.path.samestat(os.fstat(lock.fileno()), LOCK.stat())
            except FileNotFoundError:
                # Uninstalling removed the file while this command waited.
                current = False
            if current:
                yield
                return


# Launchers


def quote_exec(path):
    value = str(path).replace("%", "%%")
    if any(ord(character) < 32 for character in value):
        raise ValueError("The install path contains a control character.")
    if re.fullmatch(r"[a-zA-Z0-9_./+@-]+", value):
        return value
    # Desktop entry value escaping precedes the Exec argument's quoting rules.
    value = re.sub(r'([\\"$`])', r"\\\1", value).replace("\\", "\\\\")
    return '"' + value + '"'


def launcher(name, arguments, extra):
    # Before Plasma 6.8, only programs that ask for it here learn from KWin which windows are open.
    text = (
        "[Desktop Entry]\nType=Application\n"
        f"Name={name}\nExec={quote_exec(BINARY)} {arguments}\n"
        f"Icon={APP_ID}\n{MARKER}\n"
        f"X-KDE-Wayland-Interfaces=org_kde_plasma_window_management\n{extra}"
    )
    return text.encode(errors="surrogateescape"), 0o644


def menu_file():
    return launcher("Desktop Collections", "--settings", "Categories=Utility;\n")


def autostart_file():
    return launcher("Desktop Collections", "--daemon", "OnlyShowIn=KDE;\n")


def mime_type(link):
    """The name of a link type in desktop files. The types of web pages are names already."""
    return link if link in PAGES else "x-scheme-handler/" + link


def handler_file(links):
    types = "".join(f"{mime_type(link)};" for link in links)
    extra = f"NoDisplay=true\nMimeType={types}\n"
    return launcher("Desktop Collections Link Router", "--route %u", extra)


def handled_links():
    found = re.search(r"(?m)^MimeType=(.*)$", read(HANDLER))
    names = found[1].split(";") if found else []
    return [name.removeprefix("x-scheme-handler/") for name in names if name]


# The running app


def call_bus(*arguments):
    """Call a method on the session bus and return whether that worked."""
    address = os.environ.get("DBUS_SESSION_BUS_ADDRESS")
    bus = f"--address={address}" if address else "--user"
    command = ["busctl", bus, "call", *arguments]
    try:
        return not subprocess.run(command, capture_output=True, timeout=5).returncode
    except (OSError, subprocess.SubprocessError):
        return False


def is_running():
    name = "org.freedesktop.DBus"
    return call_bus(name, "/org/freedesktop/DBus", name, "GetNameOwner", "s", APP_ID)


def wait_until(condition, seconds):
    deadline = time.monotonic() + seconds
    while not condition() and time.monotonic() < deadline:
        time.sleep(0.05)


def quit_app():
    if is_running():
        call_bus(APP_ID, "/DesktopCollections", APP_ID, "Quit")
        wait_until(lambda: not is_running(), 5)


def start_app(*arguments):
    """Start the app independently of this process and return whether it runs."""
    # In a scope of its own, the app stays open when the update service ends.
    unit = f"app-{APP_ID}-{uuid.uuid4().hex}.scope"
    scope = ["systemd-run", "--user", "--scope", "--collect", "--quiet", "--slice=app.slice"]
    journal = ["systemd-cat", f"--identifier={BINARY.name}"]
    for prefix in ([*scope, f"--unit={unit}", *journal], []):
        try:
            process = subprocess.Popen(
                [*prefix, str(BINARY), *arguments],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
        except OSError:
            continue
        wait_until(lambda: process.poll() is not None or is_running(), 5)
        if not process.returncode:
            return is_running()
    return False


def restart_app(settings=False):
    """Start the app or replace the running one, and say what happened."""
    was_running = is_running()
    if not os.environ.get("WAYLAND_DISPLAY"):
        if was_running:
            say("Restart Desktop Collections to use the new version.")
        else:
            say("Open Desktop Collections from the application menu.")
        return
    quit_app()
    if start_app("--settings" if settings else "--daemon"):
        say("Restarted Desktop Collections." if was_running else "Started Desktop Collections.")
    else:
        problem = "Desktop Collections did not start. Open it from the application menu."
        print(problem, file=sys.stderr)


def program_version(program):
    command = [str(program), "--version"]
    result = subprocess.run(command, capture_output=True, text=True, timeout=15)
    found = re.fullmatch(r"desktop-collections (\S+)\n", result.stdout)
    if result.returncode or not found:
        reason = (result.stderr.splitlines() or ["It did not report its version."])[0]
        raise ValueError(f"{program} does not run on this computer. {reason}")
    return found[1]


# Install and uninstall


def require_install():
    if not is_ours(MENU) or not BINARY.exists():
        raise ValueError("Install Desktop Collections first.")


def owns_programs():
    """Whether the files in ~/.local/bin come from an earlier installation."""
    return (
        f"\nExec={quote_exec(BINARY)} " in read(MENU)
        or MARKER in read(HELPER)
        or (BINARY.is_symlink() and BINARY.resolve().parent == OLD_PROGRAMS.resolve())
    )


def icon_source():
    # Beside the program in a release, and in the shared folder of a checkout.
    folder = Path(__file__).resolve().parent.parent
    for name in ("desktop-collections.svg", "shared/assets/icon.svg"):
        if (folder / name).is_file():
            return folder / name
    return None


def remove_old_programs():
    for name in OLD_NAMES:
        (OLD_PROGRAMS / f"desktop-collections{name}").unlink(missing_ok=True)
    remove_empty(OLD_PROGRAMS, OLD_PROGRAMS.parent)
    OLD_LOCK.unlink(missing_ok=True)


def install(program, restart=None, settings=False):
    if not program.is_file() or not os.access(program, os.X_OK):
        raise ValueError(f"Build the program first. {program} is missing.")
    program_version(program)
    check_replaceable(MENU)
    if not owns_programs():
        check_replaceable(BINARY)
        check_replaceable(HELPER)

    first = not MENU.exists()
    if restart is None:
        restart = is_running()
    files = {
        BINARY: (program.read_bytes(), 0o755),
        HELPER: (Path(__file__).read_bytes(), 0o755),
    }
    if icon := icon_source():
        files[ICON] = (icon.read_bytes(), 0o644)
    if is_ours(AUTOSTART):
        files[AUTOSTART] = autostart_file()
    if is_ours(HANDLER):
        files[HANDLER] = handler_file(handled_links())
    if is_ours(TIMER):
        files.update(update_units())
    if OLD_LINKS.exists() and not LINKS.exists():
        files[LINKS] = (OLD_LINKS.read_bytes(), 0o600)
    files[MENU] = menu_file()
    can_restart = restart and os.environ.get("WAYLAND_DISPLAY")
    write_files(files, before=quit_app if can_restart else None)
    if TIMER in files:
        systemctl("daemon-reload")
    OLD_LINKS.unlink(missing_ok=True)
    AVAILABLE.unlink(missing_ok=True)
    remove_old_programs()

    say(f"Installed {BINARY}")
    if str(BINARY.parent) not in os.environ.get("PATH", "").split(os.pathsep):
        say(f"{BINARY.parent} is not in your PATH, so a terminal needs the full path.")
    if restart:
        restart_app(settings=settings or first)


def uninstall():
    updates_off()
    links_disable()
    remove_ours(AUTOSTART)
    ours = owns_programs()
    program = BINARY if ours and BINARY.exists() else OLD_PROGRAMS / BINARY.name
    if program.exists():
        settings = (SETTINGS / "settings.json").resolve()
        for option in ("--quit", "--disable-shortcuts"):
            saved = read(settings)
            try:
                run_app(program, option)
                wait_until(lambda: not is_running(), 5)
            except (OSError, subprocess.SubprocessError):
                say(f"Could not run {program} {option}")
        # This also turned the shortcuts off in the settings. After another install they should work.
        if saved != read(settings):
            write_files({settings: (saved.encode(errors="surrogateescape"), 0o600)})
    if ours:
        BINARY.unlink(missing_ok=True)
        HELPER.unlink(missing_ok=True)
    remove_old_programs()
    remove_ours(MENU)
    for path in (ICON, AVAILABLE, LOCK):
        path.unlink(missing_ok=True)
    remove_empty(STATE, SETTINGS)
    say("Removed Desktop Collections.")
    for folder in (SETTINGS, STATE):
        if folder.exists():
            say(f"Your data stays in {folder}")


def run_app(program, option):
    subprocess.run([str(program), option], check=True, timeout=25, stdout=subprocess.DEVNULL)


# Links


def links_of(groups):
    """The link types of some groups. The browser comes before the pages, which depend on it."""
    links = [scheme for group in groups for scheme in SCHEMES[group]]
    return links + list(PAGES) if "web" in groups else links


def current_handler(link):
    command = ["xdg-mime", "query", "default", mime_type(link)]
    try:
        result = subprocess.run(command, capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.SubprocessError):
        return ""
    handler = result.stdout.strip()
    known = re.fullmatch(r"[a-zA-Z0-9._+@-]+\.desktop", handler) and handler != LINK_FILE
    return handler if known else ""


def mime_values(text):
    parser = configparser.ConfigParser(interpolation=None, strict=False)
    parser.optionxform = str
    parser.read_string(text)
    return dict(parser["Default Applications"]) if "Default Applications" in parser else {}


def edit_mime(text, edits, erase_empty_group=False):
    lines = text.splitlines(keepends=True)
    start = next((i for i, line in enumerate(lines) if line.strip() == GROUP), len(lines))
    if start == len(lines):
        if not any(value is not None for value in edits.values()):
            return text
        if lines and not lines[-1].endswith("\n"):
            lines[-1] += "\n"
        lines.append(GROUP + "\n")
    end = start + 1
    while end < len(lines) and not lines[end].lstrip().startswith("["):
        end += 1
    pending = dict(edits)
    group = []
    for line in lines[start + 1 : end]:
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


def apps(value):
    return [app.strip() for app in (value or "").split(";") if app.strip()]


def opens_with_us(value):
    return apps(value)[:1] == [LINK_FILE]


def without_us(value):
    """The apps in an entry except ours, or None when that leaves nothing."""
    return "".join(f"{app};" for app in apps(value) if app != LINK_FILE) or None


def load_links():
    """What to restore for the links that we open, and which app opened them before."""
    try:
        state = json.loads(read(LINKS) or read(OLD_LINKS))
        if state.keys() >= {"previous", "fallbacks", "fileExisted", "groupExisted"}:
            return state
    except (ValueError, AttributeError):
        pass
    # Without this file, entries of ours are leftovers that belong to nobody.
    text = read(MIME)
    ours = {
        key: without_us(value)
        for key, value in mime_values(text).items()
        if LINK_FILE in apps(value)
    }
    rest = edit_mime(text, ours, erase_empty_group=True) if ours else text
    return {
        "previous": {},
        "fallbacks": {},
        "fileExisted": MIME.exists() and (bool(rest) or not ours),
        "groupExisted": GROUP in rest.splitlines(),
    }


def save_links(state, mime):
    """Write the link files. Without any links of ours, remove what we added."""
    # The file may be a link into a dotfiles folder.
    target = MIME.resolve()
    keep = mime or state["fileExisted"]
    files = {}
    if keep and (mime != read(MIME) or not MIME.exists()):
        mode = target.stat().st_mode & 0o777 if target.exists() else 0o600
        files[target] = (mime.encode(errors="surrogateescape"), mode)
    if state["previous"]:
        files[LINKS] = (json.dumps(state, indent=2).encode(), 0o600)
        files[HANDLER] = handler_file(state["previous"])
    write_files(files)
    if not keep:
        target.unlink(missing_ok=True)
    if not state["previous"]:
        LINKS.unlink(missing_ok=True)
        remove_ours(HANDLER)
    OLD_LINKS.unlink(missing_ok=True)
    try:
        folder = str(HANDLER.parent)
        subprocess.run(["update-desktop-database", folder], capture_output=True, timeout=5)
    except (OSError, subprocess.SubprocessError):
        pass


def links_disable(groups=()):
    state = load_links()
    text = read(MIME)
    values = mime_values(text)
    edits = {}
    for link in links_of(groups or SCHEMES):
        key = mime_type(link)
        previous = state["previous"].pop(link, without_us(values.get(key)))
        state["fallbacks"].pop(link, None)
        if opens_with_us(values.get(key)):
            edits[key] = previous
        elif LINK_FILE in apps(values.get(key)):
            edits[key] = without_us(values[key])
    if edits:
        text = edit_mime(text, edits, erase_empty_group=not state["groupExisted"])
    save_links(state, text)


def links_enable(groups):
    require_install()
    check_replaceable(HANDLER)
    state = load_links()
    text = read(MIME)
    values = mime_values(text)
    keys = {link: mime_type(link) for link in links_of(groups)}
    new = [
        link
        for link, key in keys.items()
        if link not in state["previous"] or not opens_with_us(values.get(key))
    ]
    # Take leftovers of ours out first. Otherwise the system names us as the previous app.
    for link in new:
        state["previous"].pop(link, None)
        value = values.get(keys[link])
        if LINK_FILE in apps(value):
            text = edit_mime(text, {keys[link]: without_us(value)})
    save_links(state, text)
    values = mime_values(text)
    for link in new:
        handler = current_handler(link)
        if link in PAGES and (not handler or handler != state["fallbacks"].get("https")):
            del keys[link]
            continue
        state["previous"][link] = values.get(keys[link])
        state["fallbacks"][link] = handler
    save_links(state, edit_mime(text, dict.fromkeys(keys.values(), LINK_FILE + ";")))


# Updates


def update_units():
    helper = re.sub(r'([\\"])', r"\\\1", str(HELPER)).replace("%", "%%")
    service = (
        f"[Unit]\nDescription=Update Desktop Collections\n{MARKER}\n\n"
        f'[Service]\nType=oneshot\nExecStart="{helper}" update\nTimeoutStartSec=30min\n'
    )
    timer = (
        f"[Unit]\nDescription=Look for a new version of Desktop Collections\n{MARKER}\n\n"
        "[Timer]\nOnCalendar=daily\nRandomizedDelaySec=1h\nPersistent=true\n\n"
        "[Install]\nWantedBy=timers.target\n"
    )
    return {SERVICE: (service.encode(), 0o644), TIMER: (timer.encode(), 0o644)}


def systemctl(*arguments):
    command = ["systemctl", "--user", *arguments]
    try:
        return not subprocess.run(command, capture_output=True, timeout=30).returncode
    except (OSError, subprocess.SubprocessError):
        return False


def updates_on():
    require_install()
    check_replaceable(SERVICE)
    check_replaceable(TIMER)
    write_files(update_units())
    if not systemctl("daemon-reload") or not systemctl("enable", "--now", TIMER.name):
        updates_off()
        raise ValueError(f"Automatic updates need systemd. You can run {HELPER} update yourself.")


def updates_off():
    if not is_ours(TIMER) and not is_ours(SERVICE):
        return
    systemctl("disable", "--now", TIMER.name)
    systemctl("clean", "--what=state", TIMER.name)
    # This is left when systemd does not answer.
    wants = TIMER.parent / "timers.target.wants"
    (wants / TIMER.name).unlink(missing_ok=True)
    remove_empty(wants)
    remove_ours(TIMER)
    remove_ours(SERVICE)
    systemctl("daemon-reload")


class SecureRedirects(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, file, code, message, headers, url):
        if not url.startswith("https://"):
            raise ValueError("GitHub sent an address without encryption.")
        return super().redirect_request(request, file, code, message, headers, url)


def download(url, limit):
    """Yield the contents of an address in parts, up to `limit` bytes."""
    request = urllib.request.Request(url, headers={"User-Agent": "desktop-collections-updater"})
    opener = urllib.request.build_opener(SecureRedirects)
    deadline = time.monotonic() + MAX_DOWNLOAD_SECONDS
    size = 0
    try:
        with opener.open(request, timeout=30) as response:
            while part := response.read(1 << 16):
                size += len(part)
                if size > limit or time.monotonic() > deadline:
                    raise ValueError("The download is larger or slower than expected.")
                yield part
    except urllib.error.HTTPError as error:
        raise ValueError(f"GitHub answered with error {error.code}. Try again later.") from error
    except (OSError, http.client.HTTPException) as error:
        reason = getattr(error, "reason", None) or error
        raise ValueError(f"Could not reach GitHub ({reason}).") from error


def number(version):
    """A stable version like 1.2.3 as a tuple, or None."""
    part = "(0|[1-9][0-9]{0,8})"
    found = re.fullmatch(rf"{part}\.{part}\.{part}", version)
    return tuple(map(int, found.groups())) if found else None


def is_newer(version, installed):
    core, _, preview = installed.partition("-")
    # A preview comes before the stable version of the same number.
    return (number(version), True) > (number(core) or (), not preview)


def archive_name(version):
    return f"desktop-collections-linux-{version}-{platform.machine()}.tar.gz"


def newest_version():
    """The newest stable version that has files for this computer, or None."""
    answer = b"".join(download(RELEASES, MAX_ANSWER))
    versions = []
    try:
        for release in json.loads(answer):
            system, _, version = release["tag_name"].partition("-v")
            stable = not release["draft"] and not release["prerelease"] and number(version)
            archive = archive_name(version)
            files = {asset["name"] for asset in release["assets"]}
            if system == "linux" and stable and {archive, archive + ".sha256"} <= files:
                versions.append(version)
    except (ValueError, KeyError, TypeError, AttributeError) as error:
        raise ValueError("GitHub sent an unexpected answer. Try again later.") from error
    return max(versions, key=number, default=None)


def unpack(archive, folder):
    """Unpack a release, which consists of plain files and folders."""
    size = 0
    with tarfile.open(archive, "r:gz") as source:
        for member in source:
            name = PurePosixPath(member.name)
            size += member.size
            if name.is_absolute() or ".." in name.parts or not (member.isfile() or member.isdir()):
                raise ValueError("The download contains an unexpected file. Nothing was changed.")
            if size > MAX_UNPACKED:
                raise ValueError("The download is larger than expected. Nothing was changed.")
            target = folder / name
            if member.isdir():
                target.mkdir(parents=True, exist_ok=True)
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            with source.extractfile(member) as data, target.open("wb") as handle:
                shutil.copyfileobj(data, handle)
            target.chmod(0o755 if member.mode & 0o100 else 0o644)


def fetch_release(version, folder):
    """Download and check a version, and return the path of its program."""
    archive = archive_name(version)
    address = f"{DOWNLOADS}/linux-v{version}/{archive}"
    checksum = b"".join(download(address + ".sha256", 1024)).decode(errors="replace").split()
    digest = hashlib.sha256()
    with (folder / archive).open("wb") as handle:
        for part in download(address, MAX_ARCHIVE):
            digest.update(part)
            handle.write(part)
    if checksum != [digest.hexdigest(), archive]:
        raise ValueError("The download does not match its checksum. Nothing was changed.")
    try:
        unpack(folder / archive, folder)
    except (tarfile.TarError, EOFError, zlib.error) as error:
        raise ValueError("The download is damaged. Nothing was changed.") from error
    program = folder / archive.removesuffix(".tar.gz") / "bin/desktop-collections"
    try:
        contained = program_version(program)
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        message = f"Version {version} does not run on this system. Nothing was changed."
        raise ValueError(message) from error
    if contained != version:
        raise ValueError("The download contains another version. Nothing was changed.")
    return program


def update(check=False, settings=False):
    require_install()
    installed = program_version(BINARY)
    version = newest_version()
    if not version or not is_newer(version, installed):
        AVAILABLE.unlink(missing_ok=True)
        say(f"You have the newest version, {installed}.")
        return
    STATE.mkdir(parents=True, exist_ok=True, mode=0o700)
    if check:
        write_files({AVAILABLE: (version.encode(), 0o600)})
        say(f"Version {version} is available. You have {installed}.")
        return
    with tempfile.TemporaryDirectory(dir=STATE, prefix="update-") as folder:
        program = fetch_release(version, Path(folder))
        # The helper of the new version knows where that version keeps its files.
        command = [sys.executable, "-I", str(program.with_name(HELPER.name)), "install", str(program)]
        command += ["--settings"] * settings
        result = subprocess.run(command, capture_output=True, text=True, timeout=120)
    if result.returncode:
        raise ValueError(result.stderr.strip() or f"Could not install version {version}.")
    say(f"Updated Desktop Collections from {installed} to {version}.")


# Commands


def status():
    fallbacks = load_links()["fallbacks"]
    values = mime_values(read(MIME))
    result = {
        group: all(opens_with_us(values.get(mime_type(scheme))) for scheme in schemes)
        for group, schemes in SCHEMES.items()
    }
    available = read(AVAILABLE)
    result.update(
        installed=is_ours(MENU),
        autostart=is_ours(AUTOSTART),
        updates=is_ours(TIMER),
        available=available if number(available) else "",
        browser=fallbacks.get("https") or fallbacks.get("http") or "",
        editor_handler=next(filter(None, map(fallbacks.get, SCHEMES["editor"])), ""),
    )
    print(json.dumps(result))


def parse_arguments():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)

    def add(name, text, *flags):
        command = commands.add_parser(name, help=text, description=text)
        if "settings" in flags:
            command.add_argument("--settings", action="store_true", help="open Settings afterwards")
        if "state" in flags:
            command.add_argument("state", choices=("on", "off"))
        return command

    install_command = add("install", "Install a program file or replace the old one.", "settings")
    install_command.add_argument("program", type=Path)
    install_command.add_argument(
        "--restart",
        action=argparse.BooleanOptionalAction,
        help="start the app afterwards (default: only if it is running)",
    )
    add("restart", "Start or restart the app.", "settings")
    add("status", "Print the current setup as JSON.")
    add("uninstall", "Remove everything except settings and usage counts.")
    update_command = add("update", "Install the newest version from GitHub.", "settings")
    update_command.add_argument("--check", action="store_true", help="only look for a new version")
    add("updates", "Look for a new version every day and install it (default: off).", "state")
    add("autostart", "Start the app when you log in.", "state")
    add("shortcuts", "Register the global shortcuts from Settings.", "state")
    enable = add("links-enable", "Open links with Desktop Collections.")
    enable.add_argument("groups", nargs="+", choices=SCHEMES)
    disable = add("links-disable", "Open links with the previous apps again.")
    disable.add_argument("groups", nargs="*", help="web, editor, application (default: all)")
    return parser.parse_args()


def change(args):
    turn_on = getattr(args, "state", "") == "on"
    match args.command:
        case "install":
            install(args.program, restart=args.restart, settings=args.settings)
        case "restart":
            require_install()
            restart_app(settings=args.settings)
        case "uninstall":
            uninstall()
        case "updates":
            updates_on() if turn_on else updates_off()
        case "autostart" if turn_on:
            require_install()
            check_replaceable(AUTOSTART)
            write_files({AUTOSTART: autostart_file()})
        case "autostart":
            remove_ours(AUTOSTART)
        case "shortcuts":
            require_install()
            if not turn_on:
                run_app(BINARY, "--disable-shortcuts")
            elif not start_app("--daemon", "--enable-shortcuts"):
                raise ValueError("Desktop Collections did not start.")
        case "links-enable":
            links_enable(args.groups)
        case "links-disable":
            if not SCHEMES.keys() >= set(args.groups):
                raise ValueError("Choose web, editor, or application.")
            links_disable(args.groups)


def main():
    args = parse_arguments()
    try:
        if args.command == "status":
            status()
        elif os.geteuid() == 0:
            raise ValueError("Run this as your own user, without sudo.")
        elif args.command == "update":
            # The installer of the new version takes the lock.
            update(check=args.check, settings=args.settings)
        else:
            with only_one():
                change(args)
    except (ValueError, OSError, subprocess.SubprocessError, configparser.Error) as error:
        sys.exit(str(error))


if __name__ == "__main__":
    main()

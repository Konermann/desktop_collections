"""A private KDE desktop for measurements, pictures and tests.

It runs in a sandbox with an empty home folder, its own KWin and no network. Your session, settings
and windows are never part of it. Needs a KDE Plasma 6 system with bubblewrap.
"""

import array
import contextlib
import json
import mmap
import os
from pathlib import Path
import queue
import re
import shutil
import socket
import struct
import subprocess
import sys
import threading
import time

REPOSITORY = Path(__file__).resolve().parent.parent.parent
PROGRAM = REPOSITORY / "build/gpui-target/release/desktop-collections"
APP_ID = "io.github.Konermann.DesktopCollections"
HOME = Path("/home") / "demo"
INSIDE = Path("/tmp/demo")
OUTPUT = INSIDE / "output"
STARTED = Path("/tmp/started")
SETUP = Path.home() / ".local/bin/desktop-collections-setup"
META_TAB = 0x11000001
META_CTRL_UP = 0x15000013
F12 = 0x0100003B
KEYS = dict(zip("qwertyuiop", range(16, 26))) | dict(zip("asdfghjkl", range(30, 39)))
KEYS |= dict(zip("zxcvbnm", range(44, 51))) | dict(zip("1234567890", range(2, 12)))
KEYS |= {"Escape": 1, "Backspace": 14, "Tab": 15, "Return": 28, "Ctrl": 29, "Shift": 42, "Alt": 56}
KEYS |= {"Space": 57, "F4": 62, "F10": 68, "F12": 88}
KEYS |= {"Up": 103, "Left": 105, "Right": 106, "Down": 108, "Meta": 125, "Menu": 127}


def run_inside(program=PROGRAM, output=None):
    """Start the calling script again inside the sandbox. Returns only there.

    The script can write files to `output`, which is OUTPUT inside. The program can also be the installer.
    """
    if REPOSITORY.is_relative_to(INSIDE):
        return
    program = Path(program).resolve()
    missing = [tool for tool in ("bwrap", "dbus-run-session", "kwin_wayland") if not shutil.which(tool)]
    if missing:
        sys.exit(f"error: this needs {', '.join(missing)}")
    if not program.is_file():
        sys.exit(f"error: build the program first. {program} is missing.")

    runtime = f"/run/user/{os.getuid()}"
    command = ["bwrap", "--die-with-parent", "--unshare-pid", "--unshare-net", "--clearenv"]
    command += ["--unshare-uts", "--hostname", "demo", "--dev-bind", "/", "/", "--proc", "/proc"]
    # Hide the files and applications of this computer, and services that D-Bus would start.
    hidden = ["/home", "/tmp", "/run/user", "/var/lib/flatpak", "/var/lib/snapd"]
    for folder in [*hidden, "/usr/share/dbus-1/services"]:
        if Path(folder).is_dir():
            command += ["--tmpfs", folder]
    command += ["--perms", "0700", "--dir", runtime, "--dir", str(HOME)]
    command += ["--ro-bind", str(program), str(INSIDE / f"desktop-collections{program.suffix}")]
    command += ["--ro-bind", str(REPOSITORY), str(INSIDE / "repository")]
    if output:
        command += ["--bind", str(Path(output).resolve()), str(OUTPUT)]
    environment = {
        "HOME": str(HOME),
        "USER": "demo",
        "PATH": f"{HOME}/.local/bin:/usr/bin",
        "LANG": "C.UTF-8",
        "XDG_RUNTIME_DIR": runtime,
        "XDG_CURRENT_DESKTOP": "KDE",
        "XDG_SESSION_TYPE": "wayland",
        "KDE_FULL_SESSION": "true",
        "KDE_SESSION_VERSION": "6",
        # Spectacle takes the pictures.
        "KWIN_SCREENSHOT_NO_PERMISSION_CHECKS": "1",
    }
    for name, value in environment.items():
        command += ["--setenv", name, value]
    command += ["dbus-run-session", "--", sys.executable, "-I"]
    script = Path(sys.argv[0]).resolve().relative_to(REPOSITORY)
    command += [str(INSIDE / "repository" / script), *sys.argv[1:]]
    sys.exit(subprocess.run(command).returncode)


def write(path, text):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def call(service, path, interface, method, *arguments):
    """Call a method on the session bus and return the answer as text."""
    command = ["busctl", "--user", "call", service, path, interface, method, *map(str, arguments)]
    return subprocess.run(command, check=True, capture_output=True, text=True).stdout


def wait_for(condition, what, seconds=15):
    deadline = time.monotonic() + seconds
    while not (result := condition()):
        if time.monotonic() > deadline:
            raise TimeoutError(f"Waited too long for {what}")
        time.sleep(0.005)
    return result


class Wayland:
    """A small Wayland client for windows, a background and key presses."""

    def __init__(self, path):
        self.socket = socket.socket(socket.AF_UNIX)
        self.socket.connect(str(path))
        self.received = b""
        self.last_id = 1
        self.handlers = {1: self.on_display_event}
        self.available = {}
        self.screens = []
        self.titles = {}
        self.focused = ""
        self.seen = set()
        self.registry = self.last_id + 1
        self.request(1, 1, on_event=self.on_global)
        self.sync()
        self.compositor = self.bind("wl_compositor", 4)
        self.shm = self.bind("wl_shm", 1)
        self.viewporter = self.bind("wp_viewporter", 1)
        self.shell = self.bind("xdg_wm_base", 1, self.on_ping)
        self.decorations = self.bind("zxdg_decoration_manager_v1", 1)
        self.layers = self.bind("zwlr_layer_shell_v1", 1)
        self.input = self.bind("org_kde_kwin_fake_input", 4)
        self.request(self.bind("wl_seat", 1), 1, on_event=self.on_keyboard)
        self.manager = self.bind("org_kde_plasma_window_management", 1, self.on_window)
        self.send(self.input, 0, "demo", "measurements and pictures")
        self.sync()

    def send(self, target, opcode, *arguments, file=None):
        body = b""
        for value in arguments:
            if isinstance(value, str):
                text = value.encode() + b"\0"
                body += struct.pack("=I", len(text)) + text + b"\0" * (-len(text) % 4)
            else:
                body += struct.pack("=I", value & 0xFFFFFFFF)
        message = struct.pack("=II", target, (len(body) + 8) << 16 | opcode) + body
        rights = [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i", [file]))] if file else []
        self.socket.sendmsg([message], rights)

    def request(self, target, opcode, *arguments, file=None, on_event=None):
        """Send a request whose first argument is a new object, and return the object."""
        self.last_id += 1
        self.handlers[self.last_id] = on_event
        self.send(target, opcode, self.last_id, *arguments, file=file)
        return self.last_id

    def bind(self, interface, version, on_event=None):
        name, offered = self.available[interface]
        self.last_id += 1
        self.handlers[self.last_id] = on_event
        self.send(self.registry, 0, name, interface, min(version, offered), self.last_id)
        return self.last_id

    def handle_events(self, seconds=0.0):
        """Handle everything that arrives within a time."""
        deadline = time.monotonic() + seconds
        while True:
            self.socket.settimeout(max(deadline - time.monotonic(), 0.0001))
            try:
                data = self.socket.recv(1 << 16)
            except (TimeoutError, BlockingIOError):
                return
            if not data:
                raise ConnectionError("KWin closed the connection")
            self.received += data
            while len(self.received) >= 8:
                target, header = struct.unpack_from("=II", self.received)
                if len(self.received) < header >> 16:
                    break
                body, self.received = self.received[8 : header >> 16], self.received[header >> 16 :]
                if handler := self.handlers.get(target):
                    handler(header & 0xFFFF, body)
            if time.monotonic() >= deadline:
                return

    def wait_for(self, condition, what, seconds=10):
        deadline = time.monotonic() + seconds
        while not condition():
            if time.monotonic() > deadline:
                raise TimeoutError(f"Waited too long for {what}")
            self.handle_events(0.02)

    def sync(self):
        """Wait until KWin has handled all requests."""
        done = []
        self.request(1, 0, on_event=lambda *_: done.append(True))
        self.wait_for(lambda: done, "KWin")

    def on_display_event(self, opcode, body):
        if opcode == 0:
            length = struct.unpack_from("=I", body, 8)[0]
            raise ConnectionError(body[12 : 11 + length].decode())

    def on_global(self, opcode, body):
        if opcode == 0:
            name, length = struct.unpack_from("=II", body)
            interface = body[8 : 7 + length].decode()
            version = struct.unpack_from("=I", body, len(body) - 4)[0]
            self.available[interface] = name, version
            if interface == "wl_output":
                self.screens.append(self.bind(interface, 1, lambda *_: None))

    def on_ping(self, opcode, body):
        self.send(self.shell, 3, *struct.unpack("=I", body))

    def on_window(self, opcode, body):
        """Remember the titles of all windows, also of other programs."""
        if opcode == 1:
            self.request(self.manager, 1, struct.unpack("=I", body)[0], on_event=self.on_title)

    def on_title(self, opcode, body):
        if opcode == 0:
            self.seen.add(body[4:].rstrip(b"\0").decode())

    def on_keyboard(self, opcode, body):
        """Remember the title of the window that has the keyboard."""
        if opcode == 1:
            self.focused = self.titles.get(struct.unpack_from("=I", body, 4)[0], "")
        elif opcode == 2:
            self.focused = ""

    def show(self, surface, rows, target):
        """Draw rows of 32 bit pixels on a surface, scaled to a size."""
        width, height = len(rows[0]) // 4, len(rows)
        size = width * height * 4
        file = os.memfd_create("picture")
        os.ftruncate(file, size)
        with mmap.mmap(file, size) as memory:
            memory.write(b"".join(rows))
        pool = self.request(self.shm, 0, size, file=file)
        os.close(file)
        buffer = self.request(pool, 0, 0, width, height, width * 4, 1)
        viewport = self.request(self.viewporter, 1, surface)
        self.send(viewport, 2, *target)
        self.send(surface, 1, buffer, 0, 0)
        self.send(surface, 9, 0, 0, width, height)
        self.send(surface, 6)

    def add_background(self, rows, size, screen=0):
        """Put a picture behind all windows of a screen."""
        configured = []
        surface = self.request(self.compositor, 0)
        layer = self.request(
            self.layers,
            0,
            surface,
            self.screens[screen],
            0,
            "desktop",
            on_event=lambda _, body: configured.append(body),
        )
        for opcode, value in ((1, 15), (2, -1)):
            self.send(layer, opcode, value)
        self.send(surface, 6)
        self.wait_for(lambda: configured, "the background")
        self.send(layer, 6, struct.unpack_from("=I", configured[0])[0])
        self.show(surface, rows, size)
        self.sync()

    def add_window(self, app, title, width, height, rows=None):
        """Open a window and return a function that changes its title."""
        configured = []
        surface = self.request(self.compositor, 0)
        self.titles[surface] = title
        frame = self.request(
            self.shell, 2, surface, on_event=lambda _, body: configured.append(body)
        )
        window = self.request(frame, 1)
        self.send(window, 2, title)
        self.send(window, 3, app)
        decoration = self.request(self.decorations, 1, window)
        self.send(decoration, 1, 2)
        self.send(surface, 6)
        self.wait_for(lambda: configured, title)
        self.send(frame, 4, *struct.unpack("=I", configured[0]))
        self.show(surface, rows or [struct.pack("=I", 0xFF20242C) * width] * height, (width, height))
        self.sync()
        return lambda text: self.send(window, 2, text)

    def key(self, name, down):
        self.send(self.input, 10, KEYS[name], down)

    def press(self, *names):
        """Press keys together and release them in reverse order."""
        for name in names:
            self.key(name, True)
        for name in reversed(names):
            self.key(name, False)

    def move_pointer(self, x, y):
        self.send(self.input, 9, x * 256, y * 256)

    def scroll(self, way):
        """Scroll down what is under the pointer, or up if the way is negative."""
        self.send(self.input, 3, 0, int(way * 256))

    def button(self, down):
        self.send(self.input, 2, 0x110, down)

    def click(self):
        for down in (True, False):
            self.button(down)


class Desktop:
    """KWin with one virtual desktop for each name, and Desktop Collections."""

    def __init__(
        self, names, width=1600, height=1000, scale=1, screens=1, dark=True, installed=True
    ):
        self.names = names
        self.home = Path.home()
        self.applications = self.home / ".local/share/applications"
        self.lines = queue.Queue()
        self.graphics = "unknown graphics"
        self.app = None
        ids = [f"00000000-0000-4000-8000-{number:012}" for number in range(1, len(names) + 1)]
        self.desktops = dict(zip(names, ids))
        entries = "".join(
            f"Id_{number}={self.desktops[name]}\nName_{number}={name}\n"
            for number, name in enumerate(names, 1)
        )
        # Pictures with the grain that KWin adds to blurred areas would be eight times as large.
        write(
            self.home / ".config/kwinrc",
            f"[Desktops]\nNumber={len(names)}\nRows=1\n{entries}\n[Effect-blur]\nNoiseStrength=0\n",
        )
        theme = "BreezeDark" if dark else "BreezeLight"
        write(
            self.home / ".config/kdeglobals",
            Path(f"/usr/share/color-schemes/{theme}.colors").read_text(encoding="utf-8")
            + f"\n[Icons]\nTheme={'breeze-dark' if dark else 'breeze'}\n"
            + f"\n[KDE]\nAnimationDurationFactor=0\n\n[General]\nColorScheme={theme}\n",
        )
        # KWin uses Meta+Tab itself unless you take it away.
        write(
            self.home / ".config/kglobalshortcutsrc",
            "[kwin]\nWalk Through Windows=Alt+Tab,Alt+Tab,Walk Through Windows\n",
        )
        if installed:
            setup = INSIDE / "repository/linux/setup.py"
            command = [sys.executable, "-I", str(setup), "install", str(INSIDE / "desktop-collections")]
            subprocess.run(command, check=True, stdout=subprocess.DEVNULL)
        # Before Plasma 6.8, KWin lets a program press keys and see all windows only if its desktop file
        # asks for it. The name replaces the desktop file that Debian has for Python.
        python = Path(sys.executable).resolve()
        write(
            self.applications / f"{python.name}.desktop",
            f"[Desktop Entry]\nType=Application\nName=Keyboard\nExec={python}\n"
            "NoDisplay=true\n"
            "X-KDE-Wayland-Interfaces=org_kde_kwin_fake_input,org_kde_plasma_window_management\n",
        )
        # The demo applications only note that they were started, and one of them fails.
        program = self.home / ".local/bin/demo-app"
        write(program, f'#!/bin/sh\necho "$@" >> {STARTED}\n[ "$1" != broken-browser ]\n')
        program.chmod(0o755)
        # Everything from the system except its applications.
        self.system = self.home / "system"
        self.system.mkdir()
        for entry in Path("/usr/share").iterdir():
            if entry.name != "applications":
                (self.system / entry.name).symlink_to(entry)

        command = ["kwin_wayland", "--virtual", "--no-lockscreen", "--xwayland", "--socket", "demo"]
        command += ["--width", str(width * scale), "--height", str(height * scale)]
        command += ["--output-count", str(screens)]
        self.log = open("/tmp/kwin.log", "wb")
        self.kwin = subprocess.Popen(command, stdout=self.log, stderr=self.log)
        path = Path(os.environ["XDG_RUNTIME_DIR"]) / "demo"
        wait_for(path.exists, "KWin")
        os.environ["WAYLAND_DISPLAY"] = "demo"
        self.wayland = Wayland(path)
        kwin = "org.kde.KWin"
        wait_for(lambda: self.answers(kwin, "/KWin", kwin, "supportInformation"), "the KWin service")
        if scale != 1:
            for screen in range(screens):
                self.change_screen(screen, f"scale.{scale}", f"position.{screen * width},0")

    @staticmethod
    def answers(*arguments):
        with contextlib.suppress(subprocess.CalledProcessError):
            return call(*arguments)

    @staticmethod
    def change_screen(screen, *changes):
        command = ["kscreen-doctor", *(f"output.Virtual-{screen}.{change}" for change in changes)]
        backend = {"KSCREEN_BACKEND": "kwayland", "KSCREEN_BACKEND_INPROCESS": "1"}
        subprocess.run(command, check=True, capture_output=True, env=os.environ | backend)

    def add_application(self, identifier, name, icon, extra=""):
        write(
            self.applications / f"{identifier}.desktop",
            f"[Desktop Entry]\nType=Application\nName={name}\nIcon={icon}\n"
            f"Exec=demo-app {identifier} %u\n{extra}",
        )

    def script(self, code):
        """Run a KWin script."""
        path = Path(f"/tmp/script-{time.monotonic_ns()}.js")
        write(path, code)
        service = ("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting")
        call(*service, "loadScript", "ss", path, path.stem)
        call(*service, "start")
        call(*service, "unloadScript", "s", path.stem)

    def place(self, windows):
        """Move windows, given as {title: (desktop name, x, y)}."""
        self.script(
            f"const places = {json.dumps(windows)};\n"
            "for (const window of workspace.windowList()) {\n"
            "    const place = places[window.caption];\n"
            "    if (!place) continue;\n"
            "    window.desktops = workspace.desktops.filter((desktop) => desktop.name === place[0]);\n"
            "    window.frameGeometry = Object.assign({}, window.frameGeometry, {x: place[1], y: place[2]});\n"
            "}\n"
        )

    def show_desktop(self, name):
        self.script(
            "workspace.currentDesktop = "
            f"workspace.desktops.find((desktop) => desktop.name === {json.dumps(name)});"
        )

    def current_desktop(self):
        """The name of the virtual desktop on the screens."""
        command = ["busctl", "--user", "get-property", "org.kde.KWin", "/VirtualDesktopManager"]
        command += ["org.kde.KWin.VirtualDesktopManager", "current"]
        answer = subprocess.run(command, check=True, capture_output=True, text=True).stdout
        return next((name for name, desktop in self.desktops.items() if desktop in answer), answer)

    def count_desktops(self):
        command = ["busctl", "--user", "get-property", "org.kde.KWin", "/VirtualDesktopManager"]
        command += ["org.kde.KWin.VirtualDesktopManager", "count"]
        answer = subprocess.run(command, check=True, capture_output=True, text=True).stdout
        return int(answer.split()[1])

    @staticmethod
    def setup_status():
        """What Desktop Collections changed outside of its own files."""
        status = subprocess.run([SETUP, "status"], check=True, capture_output=True)
        return json.loads(status.stdout)

    def save_settings(self, **values):
        write(self.home / ".config/desktop-collections/settings.json", json.dumps(values))

    def start_app(self, *arguments, shortcuts=True):
        """Start Desktop Collections and wait until it knows the desktop and has its shortcuts."""
        environment = os.environ | {"XDG_DATA_DIRS": str(self.system)}
        self.app = subprocess.Popen(
            ["desktop-collections", "--metrics", *(arguments or ["--daemon"])],
            env=environment,
            stderr=subprocess.PIPE,
            text=True,
        )
        threading.Thread(target=self.read_lines, args=[self.app.stderr], daemon=True).start()
        self.expect(r"dc ready")
        if shortcuts:
            wait_for(lambda: self.has_shortcut(META_TAB), "the shortcuts")
        # The app prepares its graphics after the start.
        time.sleep(1)

    def has_shortcut(self, key):
        """Whether KDE sends a key, given as a Qt number, to Desktop Collections."""
        service = "org.kde.kglobalaccel", "/kglobalaccel", "org.kde.KGlobalAccel"
        answer = self.answers(*service, "globalShortcutsByKey", "(ai)(i)", 4, key, 0, 0, 0, 0)
        return APP_ID in (answer or "")

    def set_keys(self, action, *keys):
        """Give an action of Desktop Collections other keys, like the KDE settings do."""
        service = "org.kde.kglobalaccel", "/kglobalaccel", "org.kde.KGlobalAccel"
        names = APP_ID, action, "Desktop Collections", action
        numbers = [number for key in keys for number in (4, key, 0, 0, 0)]
        arguments = len(names), *names, len(keys), *numbers
        call(*service, "setForeignShortcutKeys", "asa(ai)", *arguments)

    def read_lines(self, stream):
        for line in stream:
            self.lines.put((time.perf_counter(), line.rstrip("\n")))
            if found := re.search(r'Selected GPU adapter: "(.*?)"', line):
                self.graphics = found[1]

    def forget_lines(self):
        self.wayland.handle_events()
        with contextlib.suppress(queue.Empty):
            while True:
                self.lines.get_nowait()

    def expect(self, pattern, seconds=10):
        """Wait for a line of the app and return the match. Skips other lines.

        Afterwards, line_time tells when the app wrote it.
        """
        deadline = time.monotonic() + seconds
        while True:
            self.wayland.handle_events()
            try:
                self.line_time, line = self.lines.get(timeout=0.002)
            except queue.Empty:
                if self.app.poll() is not None:
                    raise RuntimeError("Desktop Collections ended") from None
                if time.monotonic() > deadline:
                    raise TimeoutError(f"No line of the app matches {pattern}") from None
                continue
            if found := re.search(pattern, line):
                return found

    def use_shortcut(self, action):
        """Do what the shortcut of an action does, even if it has no keys."""
        component = "/component/" + APP_ID.replace(".", "_"), "org.kde.kglobalaccel.Component"
        call("org.kde.kglobalaccel", *component, "invokeShortcut", "s", action)

    def tell_app(self, *arguments):
        subprocess.run(["desktop-collections", *arguments], check=True, timeout=10)

    def stop_app(self):
        self.tell_app("--quit")
        self.app.wait(10)

    def capture(self, path, *options):
        """Take a picture with Spectacle: the whole desktop, or -a for the active window."""
        command = ["spectacle", "--background", "--nonotify", *(options or ["--fullscreen"])]
        subprocess.run([*command, "--output", str(path)], check=True, capture_output=True, timeout=30)
        wait_for(lambda: Path(path).exists() and Path(path).stat().st_size, "the picture")

    def close(self):
        for process in (self.app, self.kwin):
            if process and process.poll() is None:
                process.terminate()
                process.wait(10)

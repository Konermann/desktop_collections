"""Tests for setup.py in a throwaway home folder, with stand-ins for the desktop's own commands."""

import contextlib
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import platform
import subprocess
import tarfile
import tempfile
import threading
import unittest
from unittest import mock
import urllib.error
import warnings

SETUP = Path(__file__).resolve().parent.parent / "setup.py"
OURS = "io.github.Konermann.DesktopCollections.LinkHandler.desktop"
HTTPS = "x-scheme-handler/https"

# A file named "running" stands for the running app.
PROGRAM = """#!/bin/sh
case "$1" in
    --version) echo "desktop-collections {version}" ;;
    --quit) rm -f "$HOME/running" ;;
    --disable-shortcuts)
        settings="$HOME/.config/desktop-collections/settings.json"
        [ ! -e "$settings" ] || echo "shortcuts are off" > "$settings" ;;
    --daemon | --settings) touch "$HOME/running" ;;
esac
[ "$1" = --version ] || echo "$*" >> "$HOME/app.log"
"""
TOOLS = {
    "busctl": """
case "$*" in
    *GetNameOwner*) [ -e "$HOME/running" ] ;;
    *Quit*) rm "$HOME/running"; echo "quit" >> "$HOME/app.log" ;;
esac""",
    "systemd-run": """
while [ "${1#--}" != "$1" ]; do shift; done
echo "scope" >> "$HOME/app.log"
exec "$@" """,
    "systemd-cat": """
echo "journal $1" >> "$HOME/app.log"
shift
exec "$@" """,
    "systemctl": """
echo "$*" >> "$HOME/systemctl.log"
[ ! -e "$HOME/no-systemd" ]""",
    # Like the real one, it first looks at the defaults, then at what the launchers offer.
    "xdg-mime": f"""
type=$3
found=$(sed -n "s#^$type=\\([^;]*\\).*#\\1#p" "$HOME/.config/kde-mimeapps.list" 2>/dev/null)
handler="$HOME/.local/share/applications/{OURS}"
[ -n "$found" ] || ! grep -qs "$type;" "$handler" || found={OURS}
echo "${{found:-firefox.desktop}}" """,
    "update-desktop-database": "",
}

STARTED = ["scope", "journal --identifier=desktop-collections"]


def program(version):
    return PROGRAM.replace("{version}", version).encode()


class FakeInternet:
    """Answers requests from a dictionary and records them."""

    def __init__(self):
        self.files = {}
        self.requests = []

    def open(self, request, timeout):
        self.requests.append(request)
        answer = self.files.get(request.full_url)
        if isinstance(answer, Exception):
            raise answer
        if answer is None:
            raise urllib.error.HTTPError(request.full_url, 404, "Not Found", {}, None)
        return io.BytesIO(answer)


class SetupTest(unittest.TestCase):
    def setUp(self):
        # The app keeps running on purpose when a command ends.
        self.enterContext(warnings.catch_warnings())
        warnings.simplefilter("ignore", ResourceWarning)
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        root = Path(folder.name).resolve()
        self.home = root / "home"
        self.home.mkdir()
        self.data = self.home / ".local/share"
        self.config = self.home / ".config"
        self.state = self.home / ".local/state/desktop-collections"
        self.bin = self.home / ".local/bin"
        self.mime = self.config / "kde-mimeapps.list"
        self.tools = root / "tools"
        for name, body in TOOLS.items():
            self.write(self.tools / name, "#!/bin/sh" + body, 0o755)
        self.build = self.write(root / "build/desktop-collections", program("0.2.0"), 0o755)

        environment = {
            "HOME": str(self.home),
            "PATH": f"{self.tools}:{self.bin}:/usr/bin:/bin",
            "WAYLAND_DISPLAY": "wayland-test",
        }
        self.start(mock.patch.dict(os.environ, environment, clear=True))
        self.start(mock.patch("os.geteuid", return_value=1000))
        self.internet = FakeInternet()
        self.start(mock.patch("urllib.request.build_opener", return_value=self.internet))
        self.load()

    def start(self, patch):
        patch.start()
        self.addCleanup(patch.stop)

    def load(self):
        spec = importlib.util.spec_from_file_location("setup", SETUP)
        self.setup = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.setup)

    def write(self, path, content, mode=0o644):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content if isinstance(content, bytes) else content.encode())
        path.chmod(mode)
        return path

    def run_setup(self, *arguments):
        """Run a command and return its output."""
        output = io.StringIO()
        with mock.patch("sys.argv", ["setup.py", *map(str, arguments)]):
            with contextlib.redirect_stdout(output):
                self.setup.main()
        return output.getvalue()

    def fails(self, *arguments):
        """Run a command that has to fail and return its message."""
        with self.assertRaises(SystemExit) as caught:
            self.run_setup(*arguments)
        self.assertIsInstance(caught.exception.code, str)
        return caught.exception.code

    def status(self):
        return json.loads(self.run_setup("status"))

    def files(self):
        return {
            str(path.relative_to(self.home)): path.read_bytes()
            for path in self.home.rglob("*")
            if path.is_file() and path.suffix != ".log"
        }

    def log(self, name="app.log"):
        path = self.home / name
        lines = path.read_text().splitlines() if path.exists() else []
        path.unlink(missing_ok=True)
        return lines


class InstallTest(SetupTest):
    def test_installs_into_the_standard_folders(self):
        output = self.run_setup("install", self.build)
        app = "io.github.Konermann.DesktopCollections"
        launcher = self.data / f"applications/{app}.desktop"
        icon = self.data / f"icons/hicolor/scalable/apps/{app}.svg"
        self.assertEqual(
            {self.home / name for name in self.files()},
            {
                self.bin / "desktop-collections",
                self.bin / "desktop-collections-setup",
                launcher,
                icon,
                self.state / "setup.lock",
            },
        )
        self.assertEqual((self.bin / "desktop-collections").stat().st_mode & 0o777, 0o755)
        text = launcher.read_text()
        self.assertIn(f"\nExec={self.bin}/desktop-collections --settings\n", text)
        self.assertIn(f"\nIcon={app}\n", text)
        self.assertNotIn("PATH", output)
        self.assertTrue(self.status()["installed"])

    def test_every_launcher_asks_kwin_for_the_windows(self):
        self.run_setup("install", self.build)
        self.run_setup("autostart", "on")
        self.run_setup("links-enable", "web")
        launchers = list(self.home.rglob("*.desktop"))
        self.assertEqual(len(launchers), 3)
        # Before Plasma 6.8, KWin looks at any one of them.
        for path in launchers:
            lines = path.read_text().splitlines()
            self.assertIn("X-KDE-Wayland-Interfaces=org_kde_plasma_window_management", lines)

    def test_first_start_shows_settings(self):
        self.run_setup("install", self.build, "--restart")
        self.assertEqual(self.log(), [*STARTED, "--settings"])
        self.run_setup("install", self.build, "--restart")
        self.assertEqual(self.log(), ["quit", *STARTED, "--daemon"])
        # A running app restarts without being asked, one that is closed stays closed.
        self.run_setup("install", self.build)
        self.assertEqual(self.log(), ["quit", *STARTED, "--daemon"])
        (self.home / "running").unlink()
        self.run_setup("install", self.build)
        self.assertEqual(self.log(), [])

    def test_starts_without_systemd(self):
        self.write(self.tools / "systemd-run", "#!/bin/sh\nexit 1", 0o755)
        self.assertIn("Started", self.run_setup("install", self.build, "--restart"))
        self.assertEqual(self.log(), ["--settings"])

    def test_leaves_the_running_app_alone_outside_the_desktop_session(self):
        self.run_setup("install", self.build, "--restart")
        self.log()
        del os.environ["WAYLAND_DISPLAY"]
        self.assertIn("Restart Desktop Collections", self.run_setup("install", self.build))
        self.assertEqual(self.log(), [])

    def test_explains_a_missing_path_entry(self):
        os.environ["PATH"] = os.environ["PATH"].replace(f"{self.bin}:", "")
        self.assertIn("not in your PATH", self.run_setup("install", self.build))

    def test_moves_an_old_installation(self):
        old = self.data / "desktop-collections/bin"
        for name in ("-gpui", "-qt", "-platform", "-setup"):
            self.write(old / f"desktop-collections{name}", program("0.1.0"), 0o755)
        (old / "desktop-collections").symlink_to("desktop-collections-gpui")
        marker = "X-Desktop-Collections-Managed=true"
        launcher = f"[Desktop Entry]\nExec={old}/desktop-collections --settings\n{marker}\n"
        app = "io.github.Konermann.DesktopCollections.desktop"
        self.write(self.data / "applications" / app, launcher)
        self.write(self.config / "autostart" / app, launcher)
        types = "x-scheme-handler/http;x-scheme-handler/https;"
        self.write(self.data / "applications" / OURS, f"{launcher}MimeType={types}\n")
        entries = "".join(f"x-scheme-handler/{scheme}={OURS};\n" for scheme in ("http", "https"))
        self.write(self.mime, "[Default Applications]\n" + entries)
        links = {
            "previous": {"http": "brave.desktop;", "https": "brave.desktop;"},
            "fallbacks": {"http": "brave.desktop", "https": "brave.desktop"},
            "fileExisted": True,
            "groupExisted": True,
        }
        settings = self.config / "desktop-collections"
        self.write(settings / "links-state.json", json.dumps(links))
        self.write(settings / "settings.json", "{}")
        self.write(settings / "usage.json", "{}")
        self.write(settings / "setup.lock", "")
        self.write(self.state / "notes/other.txt", "not ours")
        self.write(self.home / "running", "")
        self.assertEqual(self.status()["browser"], "brave.desktop")

        self.run_setup("install", self.build)
        self.assertEqual(self.log(), ["quit", *STARTED, "--daemon"])
        self.assertFalse(old.parent.exists())
        # The app moves its usage counts itself when it starts.
        names = {path.name for path in settings.iterdir()}
        self.assertEqual(names, {"settings.json", "usage.json"})
        self.assertEqual(json.loads((self.state / "links-state.json").read_text()), links)
        for path in (self.config / "autostart" / app, self.data / "applications" / OURS):
            self.assertIn(f"\nExec={self.bin}/desktop-collections --", path.read_text())
        self.assertIn(f"MimeType={types}\n", (self.data / "applications" / OURS).read_text())
        status = self.status()
        self.assertTrue(status["web"] and status["autostart"] and status["installed"])

        self.run_setup("uninstall")
        self.assertIn(f"{HTTPS}=brave.desktop;", self.mime.read_text())
        self.assertTrue((self.state / "notes/other.txt").exists())

    def test_uninstalls_an_old_installation(self):
        old = self.data / "desktop-collections/bin/desktop-collections"
        self.write(old, program("0.1.0"), 0o755)
        launcher = f"[Desktop Entry]\nExec={old} --settings\nX-Desktop-Collections-Managed=true\n"
        self.write(
            self.data / "applications/io.github.Konermann.DesktopCollections.desktop", launcher
        )
        self.run_setup("uninstall")
        self.assertEqual(self.log(), ["--quit", "--disable-shortcuts"])
        self.assertEqual(self.files(), {})

    def test_replaces_only_its_own_files(self):
        foreign = self.write(self.bin / "desktop-collections", "something else", 0o755)
        self.assertIn(f"{foreign} belongs to something else", self.fails("install", self.build))
        self.run_setup("uninstall")
        self.assertEqual(self.files(), {".local/bin/desktop-collections": b"something else"})
        foreign.unlink()

        # A link that somebody made for the old folder is fine.
        old = self.data / "desktop-collections/bin/desktop-collections"
        self.write(old, program("0.1.0"), 0o755)
        foreign.symlink_to(old)
        self.run_setup("install", self.build)
        self.assertFalse(foreign.is_symlink())

    def test_a_failed_installation_changes_nothing(self):
        self.run_setup("install", self.build, "--restart")
        self.log()
        before = self.files()
        self.write(self.build, program("0.3.0"), 0o755)
        full = OSError("No space left on device")
        with mock.patch("os.fsync", side_effect=[None, full]):
            self.assertIn("No space left", self.fails("install", self.build))
        self.assertEqual(self.files(), before)
        self.assertEqual(self.log(), [])

    def test_refuses_a_program_that_does_not_run(self):
        self.run_setup("install", self.build)
        old = (self.bin / "desktop-collections").read_bytes()
        self.write(self.build, "#!/bin/sh\necho 'glibc is too old' >&2\nexit 1\n", 0o755)
        self.assertIn("does not run on this computer. glibc is too old", self.fails("install", self.build))
        self.assertEqual((self.bin / "desktop-collections").read_bytes(), old)

    def test_uninstall_leaves_only_data(self):
        settings = self.write(self.config / "desktop-collections/settings.json", "{}")
        usage = self.write(self.state / "usage.json", "{}")
        self.write(self.mime, "[Default Applications]\nimage/png=gwenview.desktop;\n")
        before = self.files()
        self.run_setup("install", self.build)
        for command in ("autostart on", "updates on", "links-enable web editor application"):
            self.run_setup(*command.split())
        self.log()
        output = self.run_setup("uninstall")
        self.assertEqual(self.log(), ["--quit", "--disable-shortcuts"])
        self.assertEqual(self.files(), before)
        self.assertIn(str(settings.parent), output)
        self.assertIn(str(usage.parent), output)

    def test_refuses_to_run_as_root(self):
        with mock.patch("os.geteuid", return_value=0):
            for command in (["install", self.build], ["update"], ["updates", "on"]):
                self.assertIn("without sudo", self.fails(*command))
        self.assertEqual(self.files(), {})

    def test_waiting_commands_survive_an_uninstall(self):
        entered = threading.Event()

        def wait():
            with self.setup.only_one():
                entered.set()

        with self.setup.only_one():
            thread = threading.Thread(target=wait)
            thread.start()
            self.assertFalse(entered.wait(0.1))
            self.setup.LOCK.unlink()
            self.state.rmdir()
        thread.join(5)
        self.assertTrue(entered.is_set() and self.setup.LOCK.exists())

    def test_quotes_paths_for_launchers_and_units(self):
        self.assertEqual(self.setup.quote_exec("/a/b-c"), "/a/b-c")
        self.assertEqual(self.setup.quote_exec('/a b/$c"%'), r'"/a b/\\$c\\"%%"')
        with mock.patch.object(self.setup, "HELPER", Path('/a b/50%/"x"')):
            service = self.setup.update_units()[self.setup.SERVICE][0].decode()
        self.assertIn(r'ExecStart="/a b/50%%/\"x\"" update', service)


class LinksTest(SetupTest):
    def setUp(self):
        super().setUp()
        self.run_setup("install", self.build)
        self.handler = self.data / "applications" / OURS

    def links(self):
        return json.loads((self.state / "links-state.json").read_text())

    def test_restores_the_previous_apps_exactly(self):
        original = f"# mine\n[Default Applications]\n{HTTPS}=brave.desktop\nimage/png=a.desktop;\n"
        self.write(self.mime, original, 0o640)
        self.run_setup("links-enable", "web")
        self.assertIn(f"{HTTPS}={OURS};", self.mime.read_text())
        status = self.status()
        self.assertTrue(status["web"])
        self.assertFalse(status["editor"])
        self.assertEqual(self.links()["fallbacks"]["https"], "brave.desktop")
        self.run_setup("links-enable", "web")
        self.run_setup("links-disable", "web")
        self.assertEqual(self.mime.read_text(), original)
        self.assertEqual(self.mime.stat().st_mode & 0o777, 0o640)
        self.assertFalse((self.state / "links-state.json").exists())

    def test_removes_a_file_that_it_created(self):
        before = self.files()
        self.run_setup("links-enable", "web", "application")
        self.run_setup("links-disable", "web")
        status = self.status()
        self.assertTrue(status["application"])
        self.assertFalse(status["web"])
        self.assertIn("MimeType=x-scheme-handler/desktop-collections;\n", self.handler.read_text())
        self.run_setup("links-disable")
        self.assertEqual(self.files(), before)

    def test_cleans_up_without_its_own_records(self):
        before = self.files()
        for command in ("links-disable", "links-enable"):
            self.run_setup("links-enable", "web")
            (self.state / "links-state.json").unlink()
            self.run_setup(command, "web")
            if command == "links-enable":
                # It must not take itself for the browser from before.
                self.assertEqual(set(self.links()["previous"].values()), {None})
                self.assertEqual(self.links()["fallbacks"]["https"], "firefox.desktop")
                self.run_setup("links-disable")
            self.assertEqual(self.files(), before)

    def test_opens_web_pages_only_if_the_browser_did(self):
        self.run_setup("links-enable", "web")
        self.assertIn(f"\ntext/html={OURS};\n", self.mime.read_text())
        self.assertIn(";text/html;application/xhtml+xml;\n", self.handler.read_text())
        # An update writes the launcher again and must not lose them.
        self.run_setup("install", self.build)
        self.assertIn(";text/html;application/xhtml+xml;\n", self.handler.read_text())
        self.run_setup("links-disable")
        self.assertFalse(self.mime.exists())

        original = "[Default Applications]\ntext/html=kate.desktop;\n"
        self.write(self.mime, original)
        self.run_setup("links-enable", "web")
        self.assertIn("text/html=kate.desktop;", self.mime.read_text())
        self.assertNotIn("text/html", self.handler.read_text())
        self.assertTrue(self.status()["web"])
        self.run_setup("links-disable", "web")
        self.assertEqual(self.mime.read_text(), original)

    def test_opens_web_links_even_if_there_was_no_browser(self):
        self.write(self.tools / "xdg-mime", "#!/bin/sh\n", 0o755)
        self.run_setup("links-enable", "web")
        self.assertTrue(self.status()["web"])
        self.assertNotIn("text/html", self.mime.read_text())
        self.run_setup("links-disable", "web")
        self.assertFalse(self.mime.exists())

    def test_adds_web_pages_to_links_from_an_older_version(self):
        self.run_setup("links-enable", "web")
        state = self.links()
        for part in ("previous", "fallbacks"):
            state[part] = {name: state[part][name] for name in ("http", "https")}
        self.write(self.state / "links-state.json", json.dumps(state))
        lines = self.mime.read_text().splitlines(keepends=True)
        self.mime.write_text("".join(line for line in lines if "html" not in line))
        self.assertTrue(self.status()["web"])
        self.run_setup("links-enable", "web")
        self.assertEqual(self.links()["fallbacks"]["text/html"], "firefox.desktop")
        self.run_setup("links-disable", "web")
        self.assertFalse(self.mime.exists())

    def test_keeps_a_choice_that_was_made_in_the_meantime(self):
        self.run_setup("links-enable", "web")
        text = self.mime.read_text().replace(f"{HTTPS}={OURS};", f"{HTTPS}=chrome.desktop;{OURS};")
        self.mime.write_text(text)
        self.assertFalse(self.status()["web"])
        self.run_setup("links-enable", "web")
        self.assertEqual(self.links()["previous"]["https"], "chrome.desktop;")
        self.assertEqual(self.links()["fallbacks"]["https"], "chrome.desktop")
        self.run_setup("links-disable")
        self.assertEqual(self.mime.read_text(), f"[Default Applications]\n{HTTPS}=chrome.desktop;\n")

    def test_keeps_a_link_to_a_dotfiles_folder(self):
        original = f"[Default Applications]\n{HTTPS}=brave.desktop;\n"
        dotfile = self.write(self.home / "dotfiles/mime", original)
        self.config.mkdir()
        self.mime.symlink_to(dotfile)
        self.run_setup("links-enable", "web")
        self.assertIn(OURS, dotfile.read_text())
        self.run_setup("links-disable", "web")
        self.assertTrue(self.mime.is_symlink())
        self.assertEqual(dotfile.read_text(), original)

    def test_rejects_unknown_groups(self):
        self.assertIn("Choose web", self.fails("links-disable", "mail"))


class UpdateTest(SetupTest):
    def setUp(self):
        super().setUp()
        self.run_setup("install", self.build)
        self.api = self.setup.RELEASES
        self.releases = []

    def release(self, version, tag=None, files=None, assets=None, checksum=None, **values):
        """Publish a version on the fake internet."""
        name = f"desktop-collections-linux-{version}-{platform.machine()}"
        # As root, for example in a container, the real helper refuses to work.
        helper = SETUP.read_text().replace("os.geteuid() == 0", "False")
        contents = {
            f"{name}/bin/desktop-collections": program(version),
            f"{name}/bin/desktop-collections-setup": helper.encode(),
            f"{name}/desktop-collections.svg": b"<svg/>",
        }
        archive = io.BytesIO()
        with tarfile.open(fileobj=archive, mode="w:gz") as target:
            for path, content in (contents | (files or {})).items():
                member = content if isinstance(content, tarfile.TarInfo) else tarfile.TarInfo(path)
                data = b"" if member is content else content
                member.size = member.size or len(data)
                member.mode = 0o755 if "/bin/" in path else 0o644
                target.addfile(member, io.BytesIO(data) if data else None)
        data = archive.getvalue()
        tag = tag or f"linux-v{version}"
        address = f"https://github.com/Konermann/desktop_collections/releases/download/{tag}/"
        checksum = checksum or hashlib.sha256(data).hexdigest()
        self.internet.files[address + name + ".tar.gz"] = data
        self.internet.files[f"{address}{name}.tar.gz.sha256"] = f"{checksum}  {name}.tar.gz\n".encode()
        assets = [f"{name}.tar.gz", f"{name}.tar.gz.sha256"] if assets is None else assets
        self.releases.append(
            {"tag_name": tag, "draft": False, "prerelease": False}
            | {"assets": [{"name": asset} for asset in assets]}
            | values
        )
        self.internet.files[self.api] = json.dumps(self.releases).encode()

    def installed(self):
        return self.setup.program_version(self.bin / "desktop-collections")

    def fails_unchanged(self, message):
        before = self.files()
        self.assertIn(message, self.fails("update"))
        self.assertEqual(self.files(), before)
        self.assertEqual(self.log(), [])

    def test_is_off_and_silent_until_somebody_turns_it_on(self):
        self.assertFalse(self.status()["updates"])
        for command in ("autostart on", "links-enable web", "shortcuts on", "updates on"):
            self.run_setup(*command.split())
        self.assertEqual(self.internet.requests, [])
        self.assertTrue(self.status()["updates"])

    def test_timer_exists_only_while_updates_are_on(self):
        units = self.config / "systemd/user"
        before = self.files()
        self.run_setup("updates", "on")
        service = (units / "desktop-collections-update.service").read_text()
        self.assertIn(f'ExecStart="{self.bin}/desktop-collections-setup" update\n', service)
        timer = (units / "desktop-collections-update.timer").read_text()
        for line in ("OnCalendar=daily", "RandomizedDelaySec=1h", "Persistent=true"):
            self.assertIn(line, timer)
        name = "desktop-collections-update.timer"
        self.assertEqual(self.log("systemctl.log"), ["--user daemon-reload", f"--user enable --now {name}"])
        self.run_setup("install", self.build)
        self.assertEqual(self.log("systemctl.log"), ["--user daemon-reload"])
        self.run_setup("updates", "off")
        self.assertEqual(
            self.log("systemctl.log"),
            [f"--user disable --now {name}", f"--user clean --what=state {name}", "--user daemon-reload"],
        )
        self.assertEqual(self.files(), before)

        (self.home / "no-systemd").touch()
        before = self.files()
        self.assertIn("need systemd", self.fails("updates", "on"))
        self.assertEqual(self.files(), before)

    def test_installs_the_newest_stable_version(self):
        self.release("0.9.0")
        self.release("0.10.0")
        self.release("0.10.0", tag="macos-v0.12.0")
        self.release("0.11.0", prerelease=True)
        self.release("0.12.0", draft=True)
        self.release("0.13.0-rc.1")
        self.release("0.14.0", assets=[])
        self.release("0.15.0", assets=["desktop-collections-linux-0.15.0-other.tar.gz"])
        self.assertIn("0.10.0 is available", self.run_setup("update", "--check"))
        self.assertEqual(self.installed(), "0.2.0")
        self.assertEqual(self.status()["available"], "0.10.0")

        (self.home / "running").touch()
        self.assertIn("from 0.2.0 to 0.10.0", self.run_setup("update", "--settings"))
        self.assertEqual(self.installed(), "0.10.0")
        self.assertEqual(self.log(), ["quit", *STARTED, "--settings"])
        self.assertEqual(self.status()["available"], "")
        self.assertEqual({path.name for path in self.state.iterdir()}, {"setup.lock"})
        self.assertIn("newest version, 0.10.0", self.run_setup("update"))

        agents = {request.get_header("User-agent") for request in self.internet.requests}
        self.assertEqual(agents, {"desktop-collections-updater"})

    def test_never_goes_back(self):
        self.release("0.1.9")
        self.release("0.2.0")
        self.assertIn("newest version", self.run_setup("update"))
        self.assertTrue(self.setup.is_newer("0.3.0", "0.3.0-rc.1"))
        self.assertFalse(self.setup.is_newer("0.3.0", "0.3.0"))
        self.assertFalse(self.setup.is_newer("0.3.0", "0.4.0-rc.1"))
        self.internet.files[self.api] = b"[]"
        self.assertIn("newest version", self.run_setup("update"))

    def test_refuses_bad_downloads(self):
        def link(name, target):
            member = tarfile.TarInfo(name)
            member.type = tarfile.SYMTYPE
            member.linkname = target
            return member

        folder = f"desktop-collections-linux-0.3.0-{platform.machine()}"
        broken = b"#!/bin/sh\nexit 1\n"
        for message, values in (
            ("does not match its checksum", {"checksum": "0" * 64}),
            ("unexpected file", {"files": {"/etc/evil": b"x"}}),
            ("unexpected file", {"files": {f"{folder}/../../evil": b"x"}}),
            ("unexpected file", {"files": {"link": link(f"{folder}/link", "/etc")}}),
            ("does not run on this system", {"files": {f"{folder}/bin/desktop-collections": broken}}),
            ("another version", {"files": {f"{folder}/bin/desktop-collections": program("0.2.9")}}),
        ):
            with self.subTest(message):
                self.releases.clear()
                self.release("0.3.0", **values)
                self.fails_unchanged(message)
        self.assertFalse((self.home.parent / "evil").exists())

    def test_limits_sizes(self):
        self.release("0.3.0")
        with mock.patch.object(self.setup, "MAX_ARCHIVE", 100):
            self.fails_unchanged("larger or slower than expected")
        with mock.patch.object(self.setup, "MAX_UNPACKED", 100):
            self.fails_unchanged("larger than expected")
        with mock.patch.object(self.setup, "MAX_ANSWER", 10):
            self.fails_unchanged("larger or slower than expected")

    def test_explains_connection_problems(self):
        self.fails_unchanged("GitHub answered with error 404")
        self.internet.files[self.api] = urllib.error.URLError("Name or service not known")
        self.fails_unchanged("Could not reach GitHub (Name or service not known)")
        self.internet.files[self.api] = TimeoutError("timed out")
        self.fails_unchanged("Could not reach GitHub (timed out)")
        for answer in (b"", b"<html>", b"{}", b'[{"tag_name": 5}]', b'["x"]'):
            self.internet.files[self.api] = answer
            if answer == b"{}":
                continue
            self.fails_unchanged("unexpected answer")
        self.release("0.3.0")
        del self.internet.files[next(url for url in self.internet.files if url.endswith("gz"))]
        self.fails_unchanged("GitHub answered with error 404")

    def test_follows_only_encrypted_redirects(self):
        redirects = self.setup.SecureRedirects()
        request = self.setup.urllib.request.Request("https://github.com/a")
        arguments = (request, None, 302, "Found", {})
        follow = redirects.redirect_request(*arguments, "https://example.test/b")
        self.assertEqual(follow.full_url, "https://example.test/b")
        with self.assertRaises(ValueError):
            redirects.redirect_request(*arguments, "http://example.test/b")

    def test_survives_the_end_of_the_app_that_started_it(self):
        reader, writer = os.pipe()
        os.close(reader)
        code = f"import sys; sys.path.insert(0, {str(SETUP.parent)!r}); import setup; setup.say('x'); setup.say('y')"
        result = subprocess.run(
            [self.setup.sys.executable, "-B", "-c", code], stdout=writer, stderr=subprocess.PIPE
        )
        os.close(writer)
        self.assertEqual((result.returncode, result.stderr), (0, b""))


if __name__ == "__main__":
    unittest.main()

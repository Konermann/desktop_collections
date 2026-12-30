#!/usr/bin/env python3
"""Tests install.sh with a made-up release. Nothing is downloaded, started or stopped."""

import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parent.parent / "install.sh"
DOWNLOADS = "https://github.com/Konermann/desktop_collections/releases/download"
FEED = "https://api.github.com/repos/Konermann/desktop_collections/releases?per_page=100"
APP = "Desktop Collections.app"

# Stand-ins that come first in PATH. `curl` serves local files, the others only write down their use.
CURL = """#!/bin/sh
case "$*" in *"--proto =https "*) ;; *) exit 90 ;; esac
while [ "$1" != -o ]; do shift; done
exec cp "$SERVED/$(printf %s "$3" | tr -c 'a-zA-Z0-9.\\n' _)" "$2"
"""
RECORD = """#!/bin/sh
echo "$(basename "$0") $*" >> "$SERVED/calls"
"""


class InstallerTest(unittest.TestCase):
    platform = ""
    tags = ["linux-v0.9.0", "macos-v0.9.0", "{0}-v0.10.0", "{0}-v0.2.0", "{0}-v1.0.0-rc.1"]

    def setUp(self):
        folder = tempfile.TemporaryDirectory(prefix="desktop collections ")
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.served = self.root / "served"
        self.target = self.root / "Applications"
        self.tools = self.root / "tools"
        for path in (self.served, self.target, self.tools, self.root / "tmp"):
            path.mkdir()
        self.tool("curl", CURL)
        for name in ("open", "pkill"):
            self.tool(name, RECORD)
        self.tool("pgrep", "#!/bin/sh\nexit ${STILL_RUNNING:-1}\n")
        self.tool("sleep", "#!/bin/sh\n")
        self.tool("id", "#!/bin/sh\necho ${USER_ID:-1000}\n")
        # On macOS, the real one ignores TMPDIR, and leftovers would go unnoticed.
        self.tool("mktemp", '#!/bin/sh\nexec /usr/bin/mktemp -d "${2:-$TMPDIR/work.XXXXXX}"\n')
        releases = [{"tag_name": tag.format(self.platform), "body": '"tag_name": "macos-v9.9.9"'} for tag in self.tags]
        self.serve(FEED, json.dumps(releases).encode())

    def tool(self, name, text):
        path = self.tools / name
        path.write_text(text)
        path.chmod(0o755)

    def serve(self, url, data):
        name = "".join(c if c.isascii() and (c.isalnum() or c == ".") else "_" for c in url)
        (self.served / name).write_bytes(data)

    def publish(self, version, name, data, checksum=None):
        url = f"{DOWNLOADS}/{self.platform}-v{version}/{name}"
        self.serve(url, data)
        self.serve(url + ".sha256", f"{checksum or hashlib.sha256(data).hexdigest()}  {name}\n".encode())

    def install(self, *options, script=None, command=("sh", "-s", "--"), **variables):
        environment = {
            **os.environ,
            "HOME": str(self.root),
            "TMPDIR": str(self.root / "tmp"),
            "PATH": f"{self.tools}:{os.environ['PATH']}",
            "SERVED": str(self.served),
            "DESKTOP_COLLECTIONS_INSTALL_DIR": str(self.target),
            # The desktop that runs the tests must not matter.
            **dict.fromkeys(("XDG_CURRENT_DESKTOP", "KDE_SESSION_VERSION", "XDG_SESSION_TYPE"), ""),
            **variables,
        }
        result = subprocess.run(
            [*command, *options],
            input=script or SCRIPT.read_bytes(),
            capture_output=True,
            env=environment,
            cwd=self.root,
            timeout=60,
        )
        self.assertEqual([], list((self.root / "tmp").iterdir()), "temporary files remain")
        return result

    def calls(self):
        path = self.served / "calls"
        return path.read_text().splitlines() if path.exists() else []

    def assert_refused(self, result, reason):
        self.assertEqual(1, result.returncode, result)
        self.assertIn(reason, result.stderr.decode())


@unittest.skipUnless(sys.platform == "darwin", "needs macOS")
class MacInstallerTest(InstallerTest):
    platform = "macos"

    def app(self, version, damaged=False):
        folder = self.root / f"build-{version}"
        contents = folder / APP / "Contents"
        (contents / "MacOS").mkdir(parents=True)
        shutil.copy("/usr/bin/true", contents / "MacOS/Desktop Collections")
        information = {"CFBundleIdentifier": "test.app", "CFBundleExecutable": "Desktop Collections", "CFBundleShortVersionString": version}
        (contents / "Info.plist").write_bytes(plistlib.dumps(information))
        subprocess.run(["codesign", "--force", "--sign", "-", folder / APP], check=True, capture_output=True)
        if damaged:
            (contents / "Info.plist").write_bytes(plistlib.dumps({**information, "CFBundleName": "changed"}))
        archive = folder / "app.zip"
        subprocess.run(["ditto", "-c", "-k", "--keepParent", folder / APP, archive], check=True)
        return archive.read_bytes()

    def release(self, version, checksum=None, damaged=False):
        name = f"Desktop-Collections-macos-{version}-arm64.zip"
        self.publish(version, name, self.app(version, damaged), checksum)

    def installed(self):
        self.assertEqual([APP], [path.name for path in self.target.iterdir()], "only the app may remain")
        return plistlib.loads((self.target / APP / "Contents/Info.plist").read_bytes())["CFBundleShortVersionString"]

    def test_installs_the_newest_version_and_replaces_the_old_one(self):
        self.release("0.2.0")
        self.release("0.10.0")
        result = self.install("--version", "0.2.0")
        self.assertEqual((0, "0.2.0"), (result.returncode, self.installed()), result)
        (self.target / APP / "left over").write_text("")

        result = self.install()
        self.assertEqual((0, "0.10.0"), (result.returncode, self.installed()), result)
        self.assertFalse((self.target / APP / "left over").exists())
        self.assertEqual(f"open -n {self.target / APP}", self.calls()[-1])

    def test_refuses_wrong_or_damaged_downloads(self):
        self.release("0.2.0")
        self.install("--version", "0.2.0")
        self.release("0.10.0", checksum="0" * 64)
        self.assert_refused(self.install(), "checksum")
        shutil.rmtree(self.root / "build-0.10.0")
        self.release("0.10.0", damaged=True)
        self.assert_refused(self.install(), "damaged")
        self.assert_refused(self.install("--version", "3.0.0"), "could not be downloaded")
        self.assertEqual("0.2.0", self.installed())

    def test_finds_the_running_app(self):
        self.release("0.2.0")
        self.install("--version", "0.2.0")
        pattern = self.calls()[0].partition(" -f ")[2]
        program = f"{self.target / APP}/Contents/MacOS/Desktop Collections"
        self.assertRegex(program, pattern)
        self.assertRegex(f"{program} --updated-from 0.1.0", pattern)
        self.assertNotRegex(f"less {program}.log", pattern)

    def test_keeps_the_old_version_while_it_runs(self):
        self.release("0.2.0")
        self.install("--version", "0.2.0")
        self.release("0.10.0")
        self.assert_refused(self.install(STILL_RUNNING="0"), "still running")
        self.assertEqual("0.2.0", self.installed())


class LinuxInstallerTest(InstallerTest):
    platform = "linux"

    def setUp(self):
        super().setUp()
        self.tool("uname", '#!/bin/sh\n[ "$1" = -m ] && echo x86_64 || echo Linux\n')

    def release(self, version, checksum=None):
        name = f"desktop-collections-linux-{version}-x86_64"
        folder = self.root / f"build-{version}" / name
        folder.mkdir(parents=True)
        (folder / "install.sh").write_text(f'echo "installed {version} $*" >> "$SERVED/calls"\n')
        archive = folder.parent / "archive.tar.gz"
        with tarfile.open(archive, "w:gz") as tar:
            tar.add(folder, name)
        self.publish(version, f"{name}.tar.gz", archive.read_bytes(), checksum)

    def test_runs_the_installer_of_the_newest_version(self):
        self.release("0.10.0")
        result = self.install()
        self.assertEqual(["installed 0.10.0 --settings"], self.calls(), result)

    def test_refuses_a_wrong_checksum(self):
        self.release("0.10.0", checksum="0" * 64)
        self.assert_refused(self.install(), "checksum")
        self.assertEqual([], self.calls())

    def test_accepts_plasma_6_on_wayland(self):
        self.release("0.10.0")
        self.install(XDG_CURRENT_DESKTOP="KDE", KDE_SESSION_VERSION="6", XDG_SESSION_TYPE="wayland")
        self.assertEqual(["installed 0.10.0 --settings"], self.calls())

    def test_refuses_computers_that_cannot_run_the_app(self):
        self.release("0.10.0")
        for reason, variables in {
            "this desktop is ubuntu:GNOME": {"XDG_CURRENT_DESKTOP": "ubuntu:GNOME"},
            "Plasma 6 or newer": {"XDG_CURRENT_DESKTOP": "KDE", "KDE_SESSION_VERSION": "5"},
            "needs Wayland": {"XDG_CURRENT_DESKTOP": "KDE", "KDE_SESSION_VERSION": "6", "XDG_SESSION_TYPE": "x11"},
        }.items():
            with self.subTest(reason):
                self.assert_refused(self.install(**variables), reason)
        self.tool("uname", '#!/bin/sh\n[ "$1" = -m ] && echo aarch64 || echo Linux\n')
        self.assert_refused(self.install(), "x86-64")
        self.assertEqual([], self.calls())

    def test_reports_a_missing_release(self):
        self.serve(FEED, b"[]")
        self.assert_refused(self.install(), "no Linux release")
        (self.served / next(path.name for path in self.served.iterdir())).unlink()
        self.assert_refused(self.install(), "Try again later")

    def test_refuses_to_run_as_root(self):
        self.assert_refused(self.install(USER_ID="0"), "without sudo")

    def test_from_source_builds_the_checkout_of_the_script(self):
        checkout = self.root / "checkout"
        for name in ("macos/build.sh", "linux/rebuild.sh"):
            (checkout / name).parent.mkdir(parents=True)
            (checkout / name).write_text('echo "$0" >> "$SERVED/calls"\n')
        shutil.copy(SCRIPT, checkout)
        self.install("--from-source", command=("sh", str(checkout / "install.sh")))
        self.assertEqual([str(checkout / "linux/rebuild.sh")], self.calls())

    def test_an_incomplete_script_does_nothing(self):
        self.release("0.10.0")
        script = SCRIPT.read_bytes()
        for length in range(200, len(script) - 12, 97):
            self.install(script=script[:length])
        self.assertEqual([], self.calls())


del InstallerTest

if __name__ == "__main__":
    unittest.main()

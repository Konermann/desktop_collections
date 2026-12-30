#!/usr/bin/env python3
"""Offer the macOS release named in macos/VERSION through Homebrew.

Run this after the release is published. It writes the cask into your copy of
https://github.com/Konermann/homebrew-tap. Homebrew users get the new version once you push it.
"""

import argparse
from pathlib import Path
import re
import sys
import urllib.request

ROOT = Path(__file__).resolve().parent.parent
RELEASES = "https://github.com/Konermann/desktop_collections/releases/download"

TEMPLATE = """\
cask "desktop-collections" do
  version "{version}"
  sha256 "{checksum}"

  url "https://github.com/Konermann/desktop_collections/releases/download/macos-v#{{version}}/Desktop-Collections-macos-#{{version}}-arm64.zip"
  name "Desktop Collections"
  desc "App switcher that groups windows across desktops and displays"
  homepage "https://github.com/Konermann/desktop_collections"

  livecheck do
    url :url
    regex(/^macos-v(\\d+(?:\\.\\d+)+)$/i)
    strategy :github_releases
  end

  depends_on arch: :arm64
  depends_on macos: :ventura

  app "Desktop Collections.app"

  uninstall quit: "io.github.konermann.desktopcollections"

  zap trash: [
    "~/Library/Application Support/Desktop Collections",
    "~/Library/Logs/Desktop Collections",
    "~/Library/Preferences/io.github.konermann.desktopcollections.plist",
  ]
{caveats}end
"""

CAVEATS = """
  caveats <<~EOS
    Apple has not notarized this app, so macOS blocks its first start.
    Open it once, then choose "Open Anyway" in System Settings > Privacy & Security.
  EOS
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("tap", type=Path, help="folder of your copy of homebrew-tap")
    parser.add_argument("--checksum-file", type=Path, help="local .sha256 file instead of the published one")
    parser.add_argument("--notarized", action="store_true", help="leave out the note about the blocked first start")
    options = parser.parse_args()
    if not (options.tap / ".git").exists():
        sys.exit(f"{options.tap} is not a copy of homebrew-tap.")

    version = (ROOT / "macos/VERSION").read_text().strip()
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        sys.exit(f"Test versions such as {version} are not offered through Homebrew.")
    name = f"Desktop-Collections-macos-{version}-arm64.zip"
    if options.checksum_file:
        text = options.checksum_file.read_text()
    else:
        with urllib.request.urlopen(f"{RELEASES}/macos-v{version}/{name}.sha256", timeout=30) as response:
            text = response.read(1000).decode()
    found = re.fullmatch(r"([0-9a-f]{64})  (\S+)\n", text)
    if not found or found[2] != name:
        sys.exit(f"This is not the checksum of {name}.")

    cask = options.tap / "Casks/desktop-collections.rb"
    cask.parent.mkdir(exist_ok=True)
    cask.write_text(TEMPLATE.format(version=version, checksum=found[1], caveats="" if options.notarized else CAVEATS))
    print(f"Wrote {cask} for version {version}.")


if __name__ == "__main__":
    main()

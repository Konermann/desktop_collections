#!/usr/bin/env python3
"""Write the text of a GitHub release: its downloads, what is new, from the changelog, and how to install it."""

import argparse
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent.parent
TAG_RE = re.compile(r"^(macos|linux)-v([0-9]+\.[0-9]+\.[0-9]+(-(?:alpha|beta|rc)\.[0-9]+)?)$")
INSTALLER = "curl -fsSL https://raw.githubusercontent.com/Konermann/desktop_collections/main/install.sh | sh"
DOWNLOADS = "https://github.com/Konermann/desktop_collections/releases/download"

# The releases page folds up the files of every release but the newest one, so the text begins with links.
NOTES = """\
**[Download for {system}]({link}.{installer})** · {needs} · also as [{other}]({link}.{archive})

{changes}

## Install or update

{by_hand}

Or run this in a terminal. It also compares the download with its checksum.

```sh
{command}
```
"""

PLATFORMS = {
    "macos": {
        "system": "macOS",
        "needs": "macOS 13 or newer on Apple silicon",
        "installer": "dmg",
        "archive": "zip",
        "other": "ZIP file",
        "by_hand": "Open the disk image and drag the app into Applications.",
    },
    "linux": {
        "system": "Linux",
        "needs": "KDE Plasma 6 on Wayland, x86-64",
        "installer": "run",
        "archive": "tar.gz",
        "other": "archive",
        "by_hand": "Double-click the file, then choose **Launch** and **Continue**. It works without root.",
    },
}
BLOCKED = (
    " macOS blocks the first start, because Apple has not notarized the app."
    " Choose **Done**, then **Open Anyway** in **System Settings > Privacy & Security**."
)


def changelog_section(platform: str, version: str) -> str:
    changelog = (ROOT / platform / "CHANGELOG.md").read_text(encoding="utf-8")
    found = re.search(
        rf"^## \[{re.escape(version)}\](?: - \d{{4}}-\d{{2}}-\d{{2}})?\s*$(.*?)(?=^## |\Z)",
        changelog,
        re.MULTILINE | re.DOTALL,
    )
    if not found or not found[1].strip():
        raise ValueError(f"{platform}/CHANGELOG.md says nothing under '## [{version}]'.")
    return found[1].strip()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--platform", choices=("macos", "linux"), required=True)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--name", required=True, help="name of the published files without their ending")
    parser.add_argument("--blocked", action="store_true", help="say what to do if macOS blocks the first start")
    parser.add_argument("--output", type=Path, help="file to write instead of printing the text")
    args = parser.parse_args()

    match = TAG_RE.fullmatch(args.tag)
    if not match or match[1] != args.platform:
        print(f"error: tag '{args.tag}' does not match platform '{args.platform}'", file=sys.stderr)
        return 1
    version = match[2]
    try:
        changes = changelog_section(args.platform, version)
    except ValueError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1

    # The installer offers test versions only to people who ask for them.
    command = f"{INSTALLER} -s -- --version {version}" if match[3] else INSTALLER
    link = f"{DOWNLOADS}/{args.tag}/{args.name}"
    words = PLATFORMS[args.platform]
    if args.blocked:
        words["by_hand"] += BLOCKED
    notes = NOTES.format(changes=changes, command=command, link=link, **words)
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(notes, encoding="utf-8")
    else:
        print(notes, end="")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

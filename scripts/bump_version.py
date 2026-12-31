#!/usr/bin/env python3
"""Bump a platform's SemVer version across its single source of truth, manifests, changelog, and README."""

import argparse
from datetime import date
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent.parent
SEMVER_RE = re.compile(r"^([0-9]+\.[0-9]+\.[0-9]+)(?:-(alpha|beta|rc)\.[0-9]+)?$")


def update_changelog(platform: str, new_version: str) -> None:
    path = ROOT / platform / "CHANGELOG.md"
    text = path.read_text(encoding="utf-8")
    if re.search(rf"^## \[{re.escape(new_version)}\]", text, re.MULTILINE):
        return
    today = date.today().isoformat()
    marker = "## [Unreleased]\n"
    if marker not in text:
        raise ValueError(f"{path} is missing '## [Unreleased]'.")
    replacement = f"## [Unreleased]\n\n## [{new_version}] - {today}\n"
    path.write_text(text.replace(marker, replacement, 1), encoding="utf-8")


def update_downloads(platform: str, new_version: str) -> None:
    """Point the download link in the README to the new version. Test versions stay out of it."""
    if "-" in new_version:
        return
    path = ROOT / "README.md"
    updated, count = re.subn(
        rf"(/releases/download/{platform}-v)[0-9.]+(/[A-Za-z-]+-{platform}-)[0-9.]+(-)",
        rf"\g<1>{new_version}\g<2>{new_version}\g<3>",
        path.read_text(encoding="utf-8"),
    )
    if not count:
        raise ValueError(f"{path} has no download link for {platform}.")
    path.write_text(updated, encoding="utf-8")


def bump_macos(new_version: str) -> None:
    (ROOT / "macos/VERSION").write_text(f"{new_version}\n", encoding="utf-8")
    plist_path = ROOT / "macos/Resources/DesktopCollections-Info.plist"
    text = plist_path.read_text(encoding="utf-8")
    updated, count = re.subn(
        r"(<key>CFBundleShortVersionString</key>\s*<string>)[^<]+(</string>)",
        rf"\g<1>{new_version}\g<2>",
        text,
        count=1,
    )
    if count != 1:
        raise ValueError(f"Could not update CFBundleShortVersionString in {plist_path}")
    plist_path.write_text(updated, encoding="utf-8")
    update_changelog("macos", new_version)
    update_downloads("macos", new_version)


def bump_linux(new_version: str) -> None:
    (ROOT / "linux/VERSION").write_text(f"{new_version}\n", encoding="utf-8")
    cargo_path = ROOT / "linux/Cargo.toml"
    cargo_text = cargo_path.read_text(encoding="utf-8")
    updated_cargo, count = re.subn(
        r'(?ms)(^\[package\]\s.*?^version\s*=\s*")([^"]+)(")',
        rf"\g<1>{new_version}\g<3>",
        cargo_text,
        count=1,
    )
    if count != 1:
        raise ValueError(f"Could not update [package] version in {cargo_path}")
    cargo_path.write_text(updated_cargo, encoding="utf-8")

    lock_path = ROOT / "linux/Cargo.lock"
    if lock_path.is_file():
        lock_text = lock_path.read_text(encoding="utf-8")
        updated_lock, lock_count = re.subn(
            r'(?ms)(^\[\[package\]\]\s+name = "desktop-collections"\s+version = ")([^"]+)(")',
            rf"\g<1>{new_version}\g<3>",
            lock_text,
            count=1,
        )
        if lock_count != 1:
            raise ValueError(f"Could not update desktop-collections version in {lock_path}")
        lock_path.write_text(updated_lock, encoding="utf-8")
    update_changelog("linux", new_version)
    update_downloads("linux", new_version)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("platform", choices=("macos", "linux"))
    parser.add_argument("version", help="New SemVer version (e.g. 0.2.0 or 0.2.0-rc.1)")
    args = parser.parse_args()

    if not SEMVER_RE.fullmatch(args.version):
        print(
            f"error: invalid SemVer '{args.version}' (expected X.Y.Z or X.Y.Z-(alpha|beta|rc).N)",
            file=sys.stderr,
        )
        return 1

    try:
        if args.platform == "macos":
            bump_macos(args.version)
        else:
            bump_linux(args.version)
    except ValueError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1

    print(f"Updated {args.platform} version to {args.version}.")
    print(f"Next: review {args.platform}/CHANGELOG.md, run platform checks, merge via PR, then tag {args.platform}-v{args.version}.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

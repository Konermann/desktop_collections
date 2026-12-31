#!/usr/bin/env python3
"""Validate platform SemVer single-source-of-truth files, manifests, changelogs, README, and release tags."""

import argparse
import os
from pathlib import Path
import plistlib
import re
import sys

ROOT = Path(__file__).resolve().parent.parent
SEMVER_RE = re.compile(r"^([0-9]+\.[0-9]+\.[0-9]+)(?:-(alpha|beta|rc)\.[0-9]+)?$")
TAG_RE = re.compile(r"^(macos|linux)-v([0-9]+\.[0-9]+\.[0-9]+(?:-(alpha|beta|rc)\.[0-9]+)?)$")


def read_version(platform: str) -> str:
    path = ROOT / platform / "VERSION"
    if not path.is_file():
        raise ValueError(f"Missing version file: {path}")
    version = path.read_text(encoding="utf-8").strip()
    if not SEMVER_RE.fullmatch(version):
        raise ValueError(
            f"Invalid SemVer in {path}: '{version}' "
            "(expected X.Y.Z or X.Y.Z-(alpha|beta|rc).N)"
        )
    return version


def channel_for(version: str) -> tuple[str, bool]:
    match = SEMVER_RE.fullmatch(version)
    assert match is not None
    prerelease_channel = match.group(2)
    if prerelease_channel:
        return prerelease_channel, True
    return "stable", False


def check_changelog(platform: str, version: str, require_entry: bool) -> None:
    changelog = ROOT / platform / "CHANGELOG.md"
    if not changelog.is_file():
        raise ValueError(f"Missing changelog: {changelog}")
    text = changelog.read_text(encoding="utf-8")
    if "## [Unreleased]" not in text:
        raise ValueError(f"{changelog} must contain a '## [Unreleased]' heading.")
    if require_entry:
        pattern = re.compile(rf"^## \[{re.escape(version)}\](?: - \d{{4}}-\d{{2}}-\d{{2}})?$", re.MULTILINE)
        if not pattern.search(text):
            raise ValueError(f"{changelog} is missing a '## [{version}]' release section.")


def check_downloads(platform: str, version: str) -> None:
    """The README offers the newest version that is not a test version."""
    if channel_for(version)[1]:
        return
    readme = (ROOT / "README.md").read_text(encoding="utf-8")
    links = re.findall(rf"/releases/download/{platform}-v([^/]+)/[A-Za-z-]+-{platform}-([0-9.]+)-", readme)
    if not links or any(link != (version, version) for link in links):
        raise ValueError(f"README.md should offer the download of {platform} {version}, not {links}.")


def check_macos(require_changelog: bool) -> str:
    version = read_version("macos")
    plist_path = ROOT / "macos/Resources/DesktopCollections-Info.plist"
    if not plist_path.is_file():
        raise ValueError(f"Missing Info.plist: {plist_path}")
    with plist_path.open("rb") as handle:
        plist = plistlib.load(handle)
    plist_version = str(plist.get("CFBundleShortVersionString", "")).strip()
    if plist_version != version:
        raise ValueError(
            f"macos/Resources/DesktopCollections-Info.plist CFBundleShortVersionString "
            f"('{plist_version}') does not match macos/VERSION ('{version}')."
        )
    check_changelog("macos", version, require_changelog)
    check_downloads("macos", version)
    return version


def check_linux(require_changelog: bool) -> str:
    version = read_version("linux")
    cargo_path = ROOT / "linux/Cargo.toml"
    cargo_text = cargo_path.read_text(encoding="utf-8")
    pkg_match = re.search(r'(?ms)^\[package\]\s.*?^version\s*=\s*"([^"]+)"', cargo_text)
    if not pkg_match:
        raise ValueError(f"Could not find [package] version in {cargo_path}")
    cargo_version = pkg_match.group(1)
    if cargo_version != version:
        raise ValueError(
            f"linux/Cargo.toml version ('{cargo_version}') does not match linux/VERSION ('{version}')."
        )

    lock_path = ROOT / "linux/Cargo.lock"
    if lock_path.is_file():
        lock_text = lock_path.read_text(encoding="utf-8")
        lock_match = re.search(
            r'(?ms)^\[\[package\]\]\s+name = "desktop-collections"\s+version = "([^"]+)"',
            lock_text,
        )
        if not lock_match or lock_match.group(1) != version:
            found = lock_match.group(1) if lock_match else "<missing>"
            raise ValueError(
                f"linux/Cargo.lock desktop-collections version ('{found}') "
                f"does not match linux/VERSION ('{version}')."
            )

    check_changelog("linux", version, require_changelog)
    check_downloads("linux", version)
    return version


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--platform",
        choices=("all", "macos", "linux"),
        default="all",
        help="Platform version metadata to check.",
    )
    parser.add_argument(
        "--tag",
        default="",
        help="Optional release tag to validate (for example macos-v0.1.0 or linux-v0.2.0-rc.1).",
    )
    parser.add_argument(
        "--require-changelog",
        action="store_true",
        help="Require a matching '## [X.Y.Z]' section in the platform changelog.",
    )
    parser.add_argument(
        "--github-output",
        action="store_true",
        help="Write resolved version/channel outputs to GITHUB_OUTPUT when set.",
    )
    args = parser.parse_args()

    try:
        versions = {}
        require_changelog = args.require_changelog or bool(args.tag)
        if args.platform in ("all", "macos"):
            versions["macos"] = check_macos(require_changelog)
        if args.platform in ("all", "linux"):
            versions["linux"] = check_linux(require_changelog)

        if args.tag:
            match = TAG_RE.fullmatch(args.tag)
            if not match:
                raise ValueError(
                    f"Invalid release tag '{args.tag}'. "
                    "Expected macos-vX.Y.Z, linux-vX.Y.Z, or with -(alpha|beta|rc).N."
                )
            tag_platform, tag_version = match.group(1), match.group(2)
            if args.platform != "all" and tag_platform != args.platform:
                raise ValueError(f"Tag '{args.tag}' does not match platform '{args.platform}'.")
            expected = versions[tag_platform]
            if tag_version != expected:
                raise ValueError(
                    f"Tag '{args.tag}' version ('{tag_version}') does not match "
                    f"{tag_platform}/VERSION ('{expected}')."
                )
            channel, is_prerelease = channel_for(tag_version)
            print(f"platform={tag_platform}")
            print(f"version={tag_version}")
            print(f"channel={channel}")
            print(f"prerelease={'true' if is_prerelease else 'false'}")
            if args.github_output and os.environ.get("GITHUB_OUTPUT"):
                with Path(os.environ["GITHUB_OUTPUT"]).open("a", encoding="utf-8") as handle:
                    handle.write(f"platform={tag_platform}\n")
                    handle.write(f"version={tag_version}\n")
                    handle.write(f"channel={channel}\n")
                    handle.write(f"prerelease={'true' if is_prerelease else 'false'}\n")
        else:
            for plat, ver in versions.items():
                channel, _ = channel_for(ver)
                print(f"{plat}: {ver} ({channel})")
    except ValueError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

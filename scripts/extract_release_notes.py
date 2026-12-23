#!/usr/bin/env python3
"""Generate GitHub Release notes from a platform CHANGELOG.md section and scoped Git history."""

import argparse
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent
TAG_RE = re.compile(r"^(macos|linux)-v([0-9]+\.[0-9]+\.[0-9]+(?:-(alpha|beta|rc)\.[0-9]+)?)$")


def extract_changelog_section(platform: str, version: str) -> str:
    changelog = (ROOT / platform / "CHANGELOG.md").read_text(encoding="utf-8")
    header_re = re.compile(
        rf"^## \[{re.escape(version)}\](?: - \d{{4}}-\d{{2}}-\d{{2}})?\s*$",
        re.MULTILINE,
    )
    match = header_re.search(changelog)
    if not match:
        raise ValueError(f"{platform}/CHANGELOG.md is missing section '## [{version}]'.")
    start = match.end()
    next_header = re.search(r"^## \[", changelog[start:], re.MULTILINE)
    end = start + next_header.start() if next_header else len(changelog)
    body = changelog[start:end].strip()
    if not body:
        raise ValueError(f"{platform}/CHANGELOG.md section '## [{version}]' is empty.")
    return body


def previous_platform_tag(platform: str, channel: str) -> str:
    """The release of this platform before HEAD. A stable release is compared with the last stable one."""
    command = ["git", "describe", "--tags", "--abbrev=0", "--match", f"{platform}-v*"]
    if channel == "stable":
        command += ["--exclude", f"{platform}-v*-*"]
    result = subprocess.run([*command, "HEAD^"], cwd=ROOT, capture_output=True, text=True, check=False)
    return result.stdout.strip() if result.returncode == 0 else ""


def commit_highlights(platform: str, prev_tag: str) -> list[str]:
    rev_range = f"{prev_tag}..HEAD" if prev_tag else "HEAD"
    result = subprocess.run(
        ["git", "log", rev_range, "--no-merges", "--pretty=format:- %s (`%h`)", "--", platform, "shared"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode != 0:
        return []
    lines = [line.strip() for line in result.stdout.splitlines() if line.strip()]
    return lines[:30]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--platform", choices=("macos", "linux"), required=True)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--output", type=Path, default=None)
    args = parser.parse_args()

    match = TAG_RE.fullmatch(args.tag)
    if not match or match.group(1) != args.platform:
        print(f"error: tag '{args.tag}' does not match platform '{args.platform}'", file=sys.stderr)
        return 1
    version = match.group(2)
    channel = match.group(3) or "stable"
    display_platform = "macOS" if args.platform == "macos" else "Linux (KDE Plasma Wayland)"

    try:
        section = extract_changelog_section(args.platform, version)
    except ValueError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1

    prev_tag = previous_platform_tag(args.platform, channel)
    commits = commit_highlights(args.platform, prev_tag)

    parts = [
        f"# Desktop Collections for {display_platform} {version}",
        "",
        f"**Release channel:** `{channel}` (`{args.tag}`)",
        "",
        section,
    ]
    if commits:
        heading = f"## Commit Summary (since `{prev_tag}`)" if prev_tag else "## Commit Summary"
        parts.extend(["", heading, "", *commits])

    parts.extend(
        [
            "",
            "## Verification",
            "Verify downloaded archives against the attached `.sha256` checksum file before installation.",
            "",
        ]
    )
    rendered = "\n".join(parts)

    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(rendered, encoding="utf-8")
    else:
        print(rendered)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

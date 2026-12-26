#!/usr/bin/env python3
"""Check that all Rust crates have permissive licenses, and collect the license texts.

Usage: cargo metadata ... | check_licenses.py [--output FILE]
"""

import argparse
from collections import defaultdict
import json
from pathlib import Path
import re
import sys

ALLOWED = {
    "0BSD",
    "Apache-2.0",
    "Apache-2.0 WITH LLVM-exception",
    "BSD-2-Clause",
    "BSD-3-Clause",
    "BSL-1.0",
    "CC0-1.0",
    "ISC",
    "MIT",
    "Unicode-3.0",
    "Unlicense",
    "Zlib",
}
# MPL-2.0 covers only the files of this unchanged crate. See THIRD_PARTY_NOTICES.md.
REVIEWED = {"option-ext": "MPL-2.0"}
LICENSE_FILE = re.compile(r"(?i)(licen[cs]e|copying|copyright|notice|unlicense)([-_.].*)?")
RULE = "=" * 80


def is_allowed(expression):
    """Whether an SPDX expression leaves a choice of allowed licenses only."""
    tokens = re.findall(r"[()/]|[^\s()/]+", expression)[::-1]

    def one():
        token = tokens.pop()
        if token == "(":
            value = either()
            if tokens.pop() != ")":
                raise ValueError(expression)
            return value
        if tokens and tokens[-1] == "WITH":
            token = " ".join((token, tokens.pop(), tokens.pop()))
        return token in ALLOWED

    def both():
        value = one()
        while tokens and tokens[-1] == "AND":
            tokens.pop()
            value = one() and value
        return value

    def either():
        value = both()
        while tokens and tokens[-1] in ("OR", "/"):
            tokens.pop()
            value = both() or value
        return value

    try:
        return either() and not tokens
    except (IndexError, ValueError):
        return False


def shipped_crates(metadata):
    """The crates that end up in the program, without those that only build or test it."""
    links = {node["id"]: node["deps"] for node in metadata["resolve"]["nodes"]}
    root = metadata["resolve"]["root"]
    found, open_ids = set(), [root]
    while open_ids:
        identifier = open_ids.pop()
        if identifier not in found:
            found.add(identifier)
            for link in links[identifier]:
                if any(kind["kind"] is None for kind in link["dep_kinds"]):
                    open_ids.append(link["pkg"])
    return [package for package in metadata["packages"] if package["id"] in found - {root}]


def license_texts(package):
    folder = Path(package["manifest_path"]).parent
    paths = {path for path in folder.iterdir() if LICENSE_FILE.fullmatch(path.name)}
    if package.get("license_file"):
        paths.add(folder / package["license_file"])
    for path in sorted(paths):
        if path.is_file():
            lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
            yield "\n".join(line.rstrip() for line in lines).strip("\n")


def collect_texts(packages):
    texts, users, without = {}, defaultdict(list), []
    for package in packages:
        name = f"{package['name']} {package['version']}"
        # Many crates have the same text with other line breaks.
        own = {" ".join(text.split()): text for text in license_texts(package)}
        for key, text in own.items():
            texts.setdefault(key, text)
            users[key].append(name)
        if not own:
            authors = ", ".join(author.partition(" <")[0] for author in package["authors"])
            without.append(f"  {name}: {package['license']}" + (f", by {authors}" if authors else ""))
    parts = [
        "Desktop Collections for Linux contains the Rust crates below. Each license text names the\n"
        "crates that it comes with.",
    ]
    if without:
        parts.append(
            "These crates name their license without a copy of the text. The texts of these licenses\n"
            "are in this file as well.\n\n" + "\n".join(without)
        )
    for key, names in sorted(users.items(), key=lambda item: (-len(item[1]), item[1])):
        parts.append(f"{', '.join(names)}\n\n{texts[key]}")
    return f"\n\n{RULE}\n".join(parts) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--output", type=Path, help="write the license texts to this file")
    args = parser.parse_args()
    metadata = json.load(sys.stdin)

    problems = []
    for package in metadata["packages"]:
        name, expression = package["name"], package.get("license")
        if not expression:
            problems.append(f"{name} {package['version']}: names no license, only a license file")
        elif not is_allowed(expression) and REVIEWED.get(name) != expression:
            problems.append(f"{name} {package['version']}: {expression}")
    if problems:
        sys.exit("error: these crate licenses need a review:\n  " + "\n  ".join(problems))
    print(f"All {len(metadata['packages'])} crates have permissive licenses.")

    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(collect_texts(shipped_crates(metadata)), encoding="utf-8")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Validate shared behavioral fixtures and shared vector assets."""

import json
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parent.parent
FIXTURES = ROOT / "shared/fixtures"
ASSETS = ROOT / "shared/assets"


def validate_link_cases(path: Path) -> None:
    data = json.loads(path.read_text(encoding="utf-8"))
    if data.get("version") != 1:
        raise ValueError(f"{path}: expected version == 1")
    for group in ("webCases", "editorCases", "appLinkCases"):
        items = data.get(group)
        if not isinstance(items, list) or not items:
            raise ValueError(f"{path}: '{group}' must be a non-empty list")
        seen = set()
        for item in items:
            name = item.get("name")
            if not isinstance(name, str) or not name or name in seen:
                raise ValueError(f"{path}: duplicate or invalid case name in '{group}': {name!r}")
            seen.add(name)
            if not isinstance(item.get("expectValid"), bool):
                raise ValueError(f"{path}: '{name}' missing boolean expectValid")


def validate_search_cases(path: Path) -> None:
    data = json.loads(path.read_text(encoding="utf-8"))
    if data.get("version") != 1:
        raise ValueError(f"{path}: expected version == 1")
    cases = data.get("cases")
    if not isinstance(cases, list) or not cases:
        raise ValueError(f"{path}: 'cases' must be a non-empty list")
    seen = set()
    for item in cases:
        name = item.get("name")
        if not isinstance(name, str) or not name or name in seen:
            raise ValueError(f"{path}: duplicate or invalid search case name: {name!r}")
        seen.add(name)
        candidates = item.get("candidates")
        expected = item.get("expectedOrder")
        if not isinstance(item.get("query"), str) or not item["query"]:
            raise ValueError(f"{path}: '{name}' must have a non-empty query")
        if not isinstance(candidates, list) or not candidates:
            raise ValueError(f"{path}: '{name}' must have non-empty candidates")
        if not isinstance(expected, list) or not set(expected).issubset(set(candidates)):
            raise ValueError(f"{path}: '{name}' expectedOrder must be a subset of candidates")


def validate_layout_cases(path: Path) -> None:
    data = json.loads(path.read_text(encoding="utf-8"))
    if data.get("version") != 1:
        raise ValueError(f"{path}: expected version == 1")
    names = [item["name"] for item in data["cases"]]
    if not names or len(set(names)) != len(names):
        raise ValueError(f"{path}: every case needs its own name")
    for item in data["cases"]:
        if not 0 <= item["current"] < len(item["rows"]):
            raise ValueError(f"{path}: '{item['name']}' has no current row")
        if not item["fitRange"][0] <= item["fitRange"][1] or not item["usageRange"][0] <= item["usageRange"][1]:
            raise ValueError(f"{path}: '{item['name']}' has a range that ends before it starts")


def validate_svg(path: Path) -> None:
    root = ET.fromstring(path.read_text(encoding="utf-8"))
    if not root.tag.endswith("svg"):
        raise ValueError(f"{path}: root element is not <svg>")


def main() -> int:
    try:
        validate_link_cases(FIXTURES / "link-routing-cases.json")
        validate_search_cases(FIXTURES / "search-ranking-cases.json")
        validate_layout_cases(FIXTURES / "switcher-layout-cases.json")
        validate_svg(ASSETS / "icon.svg")
    except (OSError, KeyError, ET.ParseError, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    print("Shared fixtures and assets validated.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

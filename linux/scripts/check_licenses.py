#!/usr/bin/env python3
"""Verify Linux Cargo dependency licenses remain permissive (no GPL/LGPL/AGPL/proprietary crates)."""

import json
import sys

STRONG_COPYLEFT_OR_UNKNOWN = ("GPL", "LGPL", "AGPL", "CDDL", "PROPRIETARY", "MISSING", "UNLICENSED")
# Transitive upstream file-level MPL-2.0 dependency from dirs-sys (used by zed-font-kit / freedesktop-icons),
# documented in THIRD_PARTY_NOTICES.md. Keep allowlist explicit so no new non-permissive crates enter unnoticed.
ALLOWLISTED_WEAK_COPYLEFT = {
    "option-ext": "MPL-2.0",
}


def is_permissive_spdx(expr: str) -> bool:
    if not expr or not expr.strip():
        return False
    cleaned = expr.replace("(", "").replace(")", "")
    for branch in cleaned.split(" OR "):
        terms = [term.strip().upper() for term in branch.split(" AND ")]
        if not terms:
            continue
        ok = True
        for term in terms:
            tokens = [tok for tok in term.replace("/", " ").replace("-", " ").split() if tok]
            if any(bad in tokens for bad in STRONG_COPYLEFT_OR_UNKNOWN) or "MPL" in tokens:
                ok = False
                break
        if ok:
            return True
    return False


def main() -> int:
    metadata = json.load(sys.stdin)
    packages = metadata.get("packages", [])
    violations: list[tuple[str, str, str]] = []

    for pkg in packages:
        name = pkg["name"]
        version = pkg["version"]
        lic = pkg.get("license") or pkg.get("license_file") or "MISSING"
        if is_permissive_spdx(lic):
            continue
        if ALLOWLISTED_WEAK_COPYLEFT.get(name) == lic:
            continue
        violations.append((name, version, lic))

    if violations:
        print("error: disallowed or unreviewed crate licenses found:", file=sys.stderr)
        for name, version, lic in violations:
            print(f"  - {name} {version}: {lic}", file=sys.stderr)
        return 1

    print(f"License check passed across {len(packages)} resolved Linux crates.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

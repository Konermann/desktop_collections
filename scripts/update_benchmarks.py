#!/usr/bin/env python3
"""Keep the benchmark table in README.md in step with benchmarks/results.json.

    python3 scripts/update_benchmarks.py                     measure on this computer
    python3 scripts/update_benchmarks.py linux numbers.json  take over the output of the Linux script
    python3 scripts/update_benchmarks.py --check             fail if the table does not match
"""

import argparse
import datetime
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent
RESULTS = ROOT / "benchmarks" / "results.json"
README = ROOT / "README.md"
START, END = "<!-- benchmarks:start -->\n", "<!-- benchmarks:end -->"
PLATFORMS = {
    "macos": ("macOS", ["sh", "macos/scripts/benchmark_switcher.sh", "--json"]),
    "linux": ("Linux", ["python3", "linux/scripts/benchmark.py"]),
}


def time(metrics, identifier):
    for metric in metrics:
        if metric["id"] == identifier:
            value = metric["median_ms"]
            return f"{value:.0f} ms" if value >= 10 else f"{value:.1f} ms"
    return "–"


def table(results):
    platforms = [platform for platform in PLATFORMS if platform in results]
    if not platforms:
        raise SystemExit(f"error: no results in {RESULTS}")
    # Only what both platforms measure in the same way.
    shared = set.intersection(*({m["id"] for m in results[p]["metrics"]} for p in platforms))
    rows = [(m["id"], m["label"]) for m in results[platforms[0]]["metrics"] if m["id"] in shared]
    lines = [
        "| Action | " + " | ".join(PLATFORMS[p][0] for p in platforms) + " |",
        "| --- |" + " ---: |" * len(platforms),
    ]
    for identifier, label in rows:
        cells = (time(results[p]["metrics"], identifier) for p in platforms)
        lines.append(f"| {label} | " + " | ".join(cells) + " |")
    machines = "; ".join(f"{PLATFORMS[p][0]} {results[p]['version']}: {results[p]['machine']}" for p in platforms)
    setup = results[platforms[0]]["setup"]
    lines += [
        "",
        f"<sub>Median time from the input to the finished picture with {setup}. "
        f"One frame at 60 Hz takes 16.7 ms. {machines}.</sub>",
        "",
    ]
    return "\n".join(lines)


def updated_readme(results):
    text = README.read_text(encoding="utf-8")
    if text.count(START) != 1 or text.count(END) != 1:
        raise SystemExit(f"error: {README.name} must contain {START.strip()} and {END} once")
    before, rest = text.split(START)
    return before + START + table(results) + END + rest.split(END)[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("platform", nargs="?", choices=PLATFORMS)
    parser.add_argument("measurements", nargs="?", type=Path)
    parser.add_argument("--check", action="store_true")
    arguments = parser.parse_args()
    results = json.loads(RESULTS.read_text(encoding="utf-8")) if RESULTS.exists() else {}

    if arguments.check:
        if updated_readme(results) != README.read_text(encoding="utf-8"):
            raise SystemExit("error: run python3 scripts/update_benchmarks.py, the table in README.md is outdated")
        print("The benchmark table matches benchmarks/results.json")
        return

    platform = arguments.platform or ("macos" if sys.platform == "darwin" else "linux")
    if arguments.measurements:
        output = arguments.measurements.read_text(encoding="utf-8")
    else:
        print("Measuring takes about a minute. Close other programs for steady numbers.", file=sys.stderr)
        output = subprocess.run(PLATFORMS[platform][1], cwd=ROOT, stdout=subprocess.PIPE, check=True, text=True).stdout
    measured = json.loads(output)
    results[platform] = {
        "version": (ROOT / platform / "VERSION").read_text(encoding="utf-8").strip(),
        "date": datetime.date.today().isoformat(),
        **{key: measured[key] for key in ("machine", "setup", "metrics")},
    }
    RESULTS.parent.mkdir(exist_ok=True)
    ordered = {name: results[name] for name in PLATFORMS if name in results}
    RESULTS.write_text(json.dumps(ordered, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    README.write_text(updated_readme(results), encoding="utf-8")
    print(f"Updated {RESULTS.relative_to(ROOT)} and {README.name}")


if __name__ == "__main__":
    main()

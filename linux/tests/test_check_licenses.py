"""Tests for the license check of the Rust crates."""

import importlib.util
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest import mock

SCRIPT = Path(__file__).resolve().parent.parent / "scripts/check_licenses.py"
spec = importlib.util.spec_from_file_location("check_licenses", SCRIPT)
check_licenses = importlib.util.module_from_spec(spec)
spec.loader.exec_module(check_licenses)


class LicenseTest(unittest.TestCase):
    def test_reads_spdx_expressions(self):
        for expression in (
            "MIT",
            "MIT/Apache-2.0",
            "MIT / Apache-2.0",
            "Apache-2.0 OR GPL-2.0-only",
            "GPL-2.0-only OR MIT",
            "Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT",
            "(MIT OR GPL-3.0-only) AND Unicode-3.0",
        ):
            self.assertTrue(check_licenses.is_allowed(expression), expression)
        for expression in (
            "",
            "GPL-3.0-only",
            "MIT AND GPL-3.0-only",
            "(MIT OR Apache-2.0) AND LGPL-2.1-only",
            "MIT AND (GPL-2.0-only OR AGPL-3.0-only)",
            "SSPL-1.0",
            "Apache-2.0 WITH Something-else",
            "MIT OR",
            "(MIT",
            "MIT Apache-2.0",
        ):
            self.assertFalse(check_licenses.is_allowed(expression), expression)

    def run_check(self, packages, *arguments):
        links = [{"pkg": package["id"], "dep_kinds": [{"kind": package.pop("kind", None)}]} for package in packages]
        root = {"id": "root", "name": "root", "version": "1.0.0", "license": "MIT"}
        nodes = [{"id": "root", "deps": links}] + [{"id": link["pkg"], "deps": []} for link in links]
        metadata = {"packages": [root, *packages], "resolve": {"root": "root", "nodes": nodes}}
        output = io.StringIO()
        with (
            mock.patch("sys.stdin", io.StringIO(json.dumps(metadata))),
            mock.patch("sys.argv", ["check_licenses.py", *arguments]),
            mock.patch("sys.stdout", output),
        ):
            check_licenses.main()
        return output.getvalue()

    def test_names_crates_that_need_a_review(self):
        crates = [
            {"id": "a", "name": "a", "version": "1.0.0", "license": "GPL-3.0-only"},
            {"id": "b", "name": "b", "version": "2.0.0", "license": None, "license_file": "TERMS"},
            {"id": "c", "name": "option-ext", "version": "0.2.0", "license": "MPL-2.0"},
        ]
        with self.assertRaises(SystemExit) as caught:
            self.run_check(crates)
        self.assertIn("a 1.0.0: GPL-3.0-only", caught.exception.code)
        self.assertIn("b 2.0.0: names no license", caught.exception.code)
        self.assertNotIn("option-ext", caught.exception.code)

    def test_collects_each_text_once(self):
        with tempfile.TemporaryDirectory() as name:
            folder = Path(name)
            crates = []
            for crate, text in (("a", "Do what\nyou want."), ("b", "Do what you\nwant."), ("c", None), ("d", "Test")):
                (folder / crate).mkdir()
                if text:
                    (folder / crate / "LICENSE-MIT").write_text(text)
                crates.append(
                    {"id": crate, "name": crate, "version": "1.0.0", "license": "MIT"}
                    | {"manifest_path": str(folder / crate / "Cargo.toml")}
                    | {"authors": ["Ada <ada at example>"], "kind": "dev" if crate == "d" else None}
                )
            output = folder / "out/crates.txt"
            self.assertIn("All 5 crates", self.run_check(crates, "--output", str(output)))
            text = output.read_text()
        self.assertEqual(text.count("Do what"), 1)
        self.assertIn("a 1.0.0, b 1.0.0\n", text)
        self.assertIn("c 1.0.0: MIT, by Ada\n", text)
        self.assertNotIn("d 1.0.0", text)


if __name__ == "__main__":
    unittest.main()

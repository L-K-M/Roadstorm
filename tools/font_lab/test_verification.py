#!/usr/bin/env python3
"""Regressions for checkout-independent font verification and mutation rejection."""
from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[2]
GENERATOR = PROJECT / "tools/font_lab/generate_font.py"
RECIPES = PROJECT / "assets/fonts/roadstorm_ui_glyphs.json"
PRODUCING_SHA = "cca8423e610a3839f87545f6415f687ca041166b"


class VerificationTests(unittest.TestCase):
    def setUp(self) -> None:
        self.scratch = tempfile.TemporaryDirectory(prefix="font-verification-")
        self.addCleanup(self.scratch.cleanup)
        self.root = Path(self.scratch.name)
        self.font = self.root / "font.ttf"
        self.manifest = self.root / "manifest.json"
        result = self.run_generator("--source-sha", PRODUCING_SHA)
        self.assertEqual(result.returncode, 0, result.stderr)

    def run_generator(self, *arguments: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [
                sys.executable, str(GENERATOR),
                "--glyphs", str(RECIPES),
                "--output", str(self.font),
                "--manifest", str(self.manifest),
                *arguments,
            ],
            cwd=self.root,
            text=True,
            capture_output=True,
            check=False,
        )

    def test_later_checkout_verifies_without_source_sha(self) -> None:
        before = (self.font.read_bytes(), self.manifest.read_bytes())
        result = self.run_generator("--verify")
        self.assertEqual(result.returncode, 0, result.stderr)
        report = json.loads(result.stdout)
        self.assertEqual(report["repository_source_sha"], PRODUCING_SHA)
        self.assertEqual(before, (self.font.read_bytes(), self.manifest.read_bytes()))
        recorded = json.loads(self.manifest.read_text(encoding="utf-8"))
        self.assertEqual(recorded["repository_source_sha"], PRODUCING_SHA)

    def test_changed_font_still_fails_verification(self) -> None:
        original = self.font.read_bytes()
        self.font.write_bytes(bytes([original[0] ^ 1]) + original[1:])
        result = self.run_generator("--verify")
        self.assertEqual(result.returncode, 1)
        self.assertIn("TTF differs from deterministic rebuild", result.stderr)

    def test_explicit_wrong_provenance_is_rejected(self) -> None:
        result = self.run_generator("--source-sha", "later-checkout", "--verify")
        self.assertEqual(result.returncode, 1)
        self.assertIn("manifest differs from deterministic rebuild", result.stderr)


if __name__ == "__main__":
    unittest.main()

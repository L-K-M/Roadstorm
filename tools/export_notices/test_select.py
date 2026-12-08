#!/usr/bin/env python3
"""Stdlib regressions for deterministic notice selection and package controls."""
import json
import shutil
import tempfile
import unittest
from pathlib import Path

import select as selection


class NoticeSelectionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.root = Path(__file__).resolve().parents[2]

    def setUp(self):
        self.temp = Path(tempfile.mkdtemp(prefix="notice-selection-tests."))
        self.addCleanup(shutil.rmtree, self.temp, ignore_errors=True)

    def test_three_manifests_are_complete_and_deterministic(self):
        for platform in selection.PLATFORMS:
            first = selection.load_selection(self.root, platform)
            second = selection.load_selection(self.root, platform)
            self.assertEqual(first, second)
            self.assertEqual(first["platform"], platform)
            expected_count = 30 if platform == "macos" else 26
            self.assertEqual(first["notice_count"], expected_count)
            ids = {record_id for notice in first["notices"] for record_id in notice["record_ids"]}
            self.assertIn("project.unlicense", ids)
            self.assertIn("project.cc0", ids)
            self.assertIn("component.godot", ids)
            self.assertIn("font-mark.godot_logo", ids)
            self.assertTrue(all(notice["source"].startswith("licenses/") or notice["source"] == "LICENSE" for notice in first["notices"]))

    def test_stage_and_verify_all_platforms(self):
        for platform in selection.PLATFORMS:
            package = self.temp / platform
            result = selection.stage(self.root, platform, package)
            self.assertEqual(result["verdict"], "PASS", result)
            expected_count = 30 if platform == "macos" else 26
            verified = selection.verify(self.root, platform, package)
            self.assertEqual(result["expected_count"], expected_count)
            self.assertEqual(verified["expected_count"], expected_count)
            self.assertEqual(verified["verdict"], "PASS")

    def test_missing_corrupt_extra_and_wrong_platform_fail_distinctly(self):
        platform = "linux_x86_64"
        package = self.temp / "package"
        selection.stage(self.root, platform, package)
        notices = selection.load_selection(self.root, platform)["notices"]
        missing = package / notices[0]["package_path"]
        missing.unlink()
        result = selection.verify(self.root, platform, package)
        self.assertEqual(result["verdict"], "FAIL")
        self.assertIn(notices[0]["package_path"], result["missing"])

        selection.stage(self.root, platform, self.temp / "fresh")
        corrupt_package = self.temp / "fresh"
        (corrupt_package / notices[1]["package_path"]).write_bytes(b"corrupt\n")
        result = selection.verify(self.root, platform, corrupt_package)
        self.assertIn(notices[1]["package_path"], result["corrupt"])

        extra_package = self.temp / "extra"
        selection.stage(self.root, platform, extra_package)
        wrong_path = extra_package / "licenses/notices/macos/unselected.txt"
        wrong_path.parent.mkdir(parents=True)
        wrong_path.write_bytes(b"extra\n")
        result = selection.verify(self.root, platform, extra_package)
        self.assertIn("licenses/notices/macos/unselected.txt", result["extra"])
        self.assertIn("licenses/notices/macos/unselected.txt", result["wrong_platform"])

    def test_accesskit_selection_is_single_macos_only_standalone_notice(self):
        macos = selection.load_selection(self.root, "macos")
        entries = [n for n in macos["notices"] if "component.accesskit" in n["record_ids"]]
        self.assertEqual(len(entries), 1)
        entry = entries[0]
        self.assertEqual(entry["kind"], "component")
        self.assertEqual(entry["source"], "licenses/notices/macos/component-accesskit-expat.txt")
        self.assertNotEqual(entry["source"], selection.SHARED_EXPAT["source"])
        self.assertNotIn("component.accesskit", selection.SHARED_EXPAT["record_ids"])
        shared_expat = next(n for n in macos["notices"] if n["record_ids"] == selection.SHARED_EXPAT["record_ids"])
        self.assertNotEqual(entry["sha256"], shared_expat["sha256"])
        for platform in ("windows_x86_64", "linux_x86_64"):
            other = selection.load_selection(self.root, platform)
            ids = {record_id for n in other["notices"] for record_id in n["record_ids"]}
            self.assertNotIn("component.accesskit", ids)

    def test_stale_manifest_fails_closed(self):
        manifest = self.root / "tools/export_notices/selection-macos.json"
        stale = self.temp / "stale.json"
        stale.write_text("{}\n")
        with self.assertRaises(selection.SelectionError):
            selection.verify(self.root, "macos", self.temp, stale)
        self.assertTrue(manifest.is_file())


if __name__ == "__main__":
    unittest.main(verbosity=2)

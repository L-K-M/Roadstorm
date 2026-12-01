#!/usr/bin/env python3
"""Stdlib unit cases for the export-notice reconciler (no engine execution)."""
import unittest
from pathlib import Path

import reconcile


class InventoryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.root = Path(__file__).resolve().parents[2]
        cls.blocks, cls.licenses = reconcile.parse_inventory(
            (cls.root / "licenses/GODOT-COPYRIGHT-INVENTORY.txt").read_text()
        )

    def test_inventory_paragraph_and_legal_text(self):
        self.assertEqual(self.blocks["*"][0], "Expat")
        self.assertEqual(self.blocks["thirdparty/fonts/Inter*.woff2"][0], "OFL-1.1")
        self.assertIn("OFL-1.1", self.licenses)

    def test_component_classification_and_platform_gate(self):
        windows = reconcile.component_records("windows_x86_64", {}, self.blocks, self.licenses, {})
        self.assertEqual(len(windows), 25)
        self.assertEqual(next(r for r in windows if r["component"] == "godot")["notice_status"], "missing")
        self.assertEqual(next(r for r in windows if r["component"] == "vulkan")["notice_status"], "not_applicable")

    def test_observed_marker_overrides_platform_gate(self):
        windows = reconcile.component_records("windows_x86_64", {"vulkan": ["Vulkan"]}, self.blocks, self.licenses, {})
        row = next(r for r in windows if r["component"] == "vulkan")
        self.assertEqual(row["applicability"], "applicable")
        self.assertEqual(row["notice_status"], "missing")

    def test_marker_scan_crosses_chunk_boundary(self):
        class TinyStream:
            def __init__(self):
                self.data = b"x" * (reconcile.CHUNK - 3) + b"Inter Project"

            def read(self, size):
                result, self.data = self.data[:size], self.data[size:]
                return result

        self.assertEqual(reconcile.scan_stream(TinyStream(), ("Inter Project",)), ["Inter Project"])

    def test_present_requires_both_inventory_and_separate_notice(self):
        rows = reconcile.component_records("linux_x86_64", {}, self.blocks, self.licenses, {})
        self.assertTrue(all(r["notice_status"] != "present" for r in rows))
        rows = reconcile.component_records("linux_x86_64", {}, self.blocks, self.licenses, {"Expat": "licenses/GODOT-LICENSE-MIT.txt"})
        self.assertEqual(next(r for r in rows if r["component"] == "godot")["notice_status"], "present")


if __name__ == "__main__":
    unittest.main()

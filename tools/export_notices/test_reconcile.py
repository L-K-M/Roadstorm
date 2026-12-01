#!/usr/bin/env python3
"""Stdlib unit cases for the export-notice reconciler (no engine execution)."""
import hashlib
import json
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

    def test_combined_license_uses_all_atomic_paragraphs(self):
        self.assertTrue(reconcile.has_license_text("BSD-3-clause and IJG", self.licenses))
        self.assertTrue(reconcile.has_license_text("Unlicense or MIT-0", self.licenses))
        self.assertFalse(reconcile.has_license_text("BSD-3-clause and absent", self.licenses))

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

    def test_font_mark_candidate_set(self):
        rows = reconcile.font_mark_records("linux_x86_64", [], [], [], self.blocks, self.licenses, {})
        self.assertEqual(len(rows), 7)
        self.assertEqual([r["asset"] for r in rows if r["presence"] == "embedded"], [])
        self.assertTrue(all(r["notice_status"] == "not_applicable" for r in rows))
        self.assertTrue(all(r["inventory_status"] == "matched" for r in rows))

    def test_embedded_font_requires_separate_notice(self):
        stream = {"offset": 123, "sha256": reconcile.OPEN_SANS_SEMIBOLD_WOFF2_SHA256}
        rows = reconcile.font_mark_records("linux_x86_64", [stream], [], [], self.blocks, self.licenses, {})
        row = next(r for r in rows if r["asset"] == "open_sans_semibold")
        self.assertEqual(row["presence"], "embedded")
        self.assertEqual(row["notice_status"], "missing")
        self.assertIn(f"add {reconcile.notice_path('linux_x86_64', 'font-mark', 'open_sans_semibold', 'OFL-1.1')}", row["notice_action"])
        self.assertEqual(row["identified_family"], reconcile.OPEN_SANS_SEMIBOLD_FAMILY)
        present = reconcile.font_mark_records("linux_x86_64", [stream], [], [], self.blocks, self.licenses, {"OFL-1.1": "licenses/GODOT-INVENTORY-OFL-1.1.txt"})
        self.assertEqual(present[0]["notice_status"], "present")

    def test_embedded_logo_requires_attribution_and_notice(self):
        png = {"offset": 456, "width": 128, "height": 128, "sha256": reconcile.GODOT_LOGO_PNG_SHA256}
        rows = reconcile.font_mark_records("windows_x86_64", [], [png], [], self.blocks, self.licenses, {})
        row = next(r for r in rows if r["asset"] == "godot_logo")
        self.assertEqual(row["notice_status"], "missing")
        self.assertIn("Andrea Calabró", row["attribution"])
        self.assertIn("CC-BY-4.0", row["attribution"])

    def test_record_notice_paths_are_per_platform_record(self):
        notices = reconcile.load_record_notices(self.root)
        expected = reconcile.notice_path("linux_x86_64", "component", "libjpeg_turbo", "BSD-3-clause and IJG")
        self.assertEqual(notices[("linux_x86_64", "component", "libjpeg_turbo")], expected)
        self.assertNotEqual(notices[("macos", "component", "libjpeg_turbo")], expected)
        self.assertNotIn(("linux_x86_64", "component", "libjpeg_turbo"), reconcile.load_record_notices(self.root, omitted_notices=("IJG",)))

    def test_copied_notices_are_verbatim_and_indexed(self):
        inventory_path = self.root / "licenses/GODOT-COPYRIGHT-INVENTORY.txt"
        inventory = inventory_path.read_text()
        paragraphs = reconcile.legal_text_paragraphs(inventory)
        index = json.loads((self.root / "licenses/notices/index.json").read_text())
        self.assertEqual(index["record_count"], 69)
        self.assertEqual(len(index["records"]), 69)
        self.assertEqual(index["source_sha256"], hashlib.sha256(inventory_path.read_bytes()).hexdigest())
        for record in index["records"]:
            expected = []
            for source in record["legal_text_sources"]:
                paragraph = paragraphs[source["license"]][0]
                self.assertEqual(paragraph["start_line"], source["start_line"])
                self.assertEqual(paragraph["end_line"], source["end_line"])
                self.assertEqual(hashlib.sha256(paragraph["text"].encode()).hexdigest(), source["sha256"])
                expected.append(paragraph["text"])
            path = self.root / record["destination"]
            self.assertEqual(path.read_text(), "\n\n".join(expected) + "\n")
            self.assertEqual(hashlib.sha256(path.read_bytes()).hexdigest(), record["sha256"])

    def test_probe_filters_to_embedded_font_mark_rows(self):
        stream = {"offset": 123, "sha256": reconcile.OPEN_SANS_SEMIBOLD_WOFF2_SHA256}
        row = reconcile.font_mark_records("linux_x86_64", [stream], [], [], self.blocks, self.licenses, {})[0]
        probe = {"platforms": {"linux_x86_64": {"fonts_and_marks": [row]}}}
        affected, label = reconcile.probe_affected(probe, "OFL-1.1")
        self.assertEqual(affected, [row])
        self.assertEqual(label, "font/mark records")


if __name__ == "__main__":
    unittest.main()

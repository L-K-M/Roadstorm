#!/usr/bin/env python3
"""Regression tests for cosmetic-part asset registration."""

from __future__ import annotations

import json
import unittest
from pathlib import Path

import register_cosmetic_assets as registry


class CosmeticRegistryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.root = Path(__file__).resolve().parents[2]
        cls.manifest = json.loads((cls.root / "assets/manifest.json").read_text(encoding="utf-8"))
        cls.entries = [entry for entry in cls.manifest["assets"] if entry["id"].startswith(registry.PREFIX) or entry["id"] == registry.FAMILY_ID]

    def test_thirteen_entries_own_139_unique_outputs(self) -> None:
        self.assertEqual(len(self.entries), 13)
        outputs = [path for entry in self.entries for path in entry["identity"]["output_paths"]]
        self.assertEqual(len(outputs), 139)
        self.assertEqual(len(set(outputs)), 139)
        self.assertEqual(set(outputs), {str(path.relative_to(self.root)) for path in (self.root / "assets/cars/cosmetic_prep").rglob("*") if path.is_file()})

    def test_every_recorded_hash_matches(self) -> None:
        for entry in self.entries:
            self.assertEqual(set(entry["hashes"]), set(entry["identity"]["output_paths"]))
            for relative, expected in entry["hashes"].items():
                self.assertEqual(registry.digest(self.root / relative), expected)

    def test_release_exclusion_and_existing_visual_dependencies(self) -> None:
        registered = {entry["id"] for entry in self.manifest["assets"]}
        for entry in self.entries:
            # Released on the owner's 2026-12-07 approval, never on a faked review.
            self.assertTrue(entry["review"]["release_inclusion"])
            self.assertEqual(entry["review"]["status"], "pending")
            self.assertEqual(entry["review"]["release_basis"]["kind"], "owner_approval")
            self.assertEqual(entry["authoring"]["provider"], "opencode-stepfun")
            self.assertEqual(entry["authoring"]["model"], "stepfun-ai-step-plan/step-5-preview")
            self.assertTrue(set(entry["lineage"]["depends_on"]) <= registered)
            self.assertNotIn(entry["id"], entry["lineage"]["depends_on"])
        family = next(entry for entry in self.entries if entry["id"] == registry.FAMILY_ID)
        self.assertEqual(family["technical"]["registered_output_count"], 139)
        self.assertEqual(family["technical"]["mesh_count"], 114)

    def test_registry_helper_rebuilds_identical_records(self) -> None:
        self.assertEqual(registry.build_entries(self.root), self.entries)


if __name__ == "__main__":
    unittest.main()

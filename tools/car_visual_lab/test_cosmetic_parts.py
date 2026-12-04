#!/usr/bin/env python3
"""Regression tests for the bounded cosmetic-part preparation generator."""

from __future__ import annotations

import io
import json
import shutil
import tempfile
import unittest
from contextlib import redirect_stderr
from pathlib import Path
from unittest import mock

import cosmetic_parts
import generate as base


class CosmeticPartTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.repo_root = Path(__file__).resolve().parents[2]
        cls.temporary = tempfile.TemporaryDirectory()
        cls.output = Path(cls.temporary.name) / "generated"
        cls.manifest = cosmetic_parts.generate(cls.output, cls.repo_root)

    @classmethod
    def tearDownClass(cls) -> None:
        cls.temporary.cleanup()

    def copy_output(self, name: str) -> Path:
        target = Path(self.temporary.name) / name
        shutil.copytree(self.output, target)
        return target

    def rewrite_manifest(self, output: Path, manifest: dict) -> None:
        (output / "manifest.json").write_bytes(base.canonical_json(manifest))

    def test_twelve_cars_three_lods_and_original_budgets(self) -> None:
        result = cosmetic_parts.validate_output(self.output, self.repo_root)
        self.assertEqual(result["cars"], 12)
        self.assertEqual(result["lods"], 36)
        self.assertEqual(result["published_target_overruns"], [])
        self.assertEqual(len(self.manifest["cars"]), 12)
        for car in self.manifest["cars"]:
            self.assertIn(car["part_slots"], (["front_bumper", "rear_bumper"], ["front_bumper", "rear_bumper", "rear_wing"]))
            self.assertFalse(car["release_inclusion"])
            previous = None
            for lod in car["lods"]:
                low, high = base.TARGETS[lod["lod"]]
                self.assertGreaterEqual(lod["assembly"]["triangle_count"], low)
                self.assertLessEqual(lod["assembly"]["triangle_count"], high)
                if previous is not None:
                    self.assertGreater(previous, lod["assembly"]["triangle_count"])
                previous = lod["assembly"]["triangle_count"]

    def test_byte_determinism_and_intact_preservation(self) -> None:
        second = Path(self.temporary.name) / "second"
        cosmetic_parts.generate(second, self.repo_root)
        first_files = sorted(path.relative_to(self.output) for path in self.output.rglob("*") if path.is_file())
        second_files = sorted(path.relative_to(second) for path in second.rglob("*") if path.is_file())
        self.assertEqual(first_files, second_files)
        for relative in first_files:
            self.assertEqual((self.output / relative).read_bytes(), (second / relative).read_bytes())
        for car in self.manifest["cars"]:
            for lod in car["lods"]:
                committed = self.repo_root / lod["intact_reference_path"]
                self.assertEqual(base.sha256_file(committed), lod["intact_reference_sha256"])
                recipe = base.read_json(self.repo_root / car["visual_recipe"]["path"])
                handling = base.read_json(self.repo_root / car["handling_recipe"]["path"])
                intact = base.generate_mesh(recipe, handling, lod["lod"])
                slug = Path(car["visual_recipe"]["path"]).parent.name
                expected = base.obj_text(intact, f"{handling['display_name']}_LOD{lod['lod']}", f"{slug}.mtl")
                self.assertEqual(lod["intact_reference_sha256"], base.sha256_bytes(expected.encode("utf-8")))

    def test_parts_are_local_closed_and_within_detached_limit(self) -> None:
        for car in self.manifest["cars"]:
            for lod in car["lods"]:
                for part in lod["parts"]:
                    self.assertLessEqual(part["triangle_count"], cosmetic_parts.DETACHED_TRIANGLE_LIMIT)
                    self.assertEqual(part["attachment"]["rotation_degrees"], [0.0, 0.0, 0.0])
                    self.assertEqual(part["attachment"]["scale"], [1.0, 1.0, 1.0])
                    self.assertEqual(part["impact_region_local"], part["local_bounds"])
                    if part["slot"] == "front_bumper":
                        self.assertLess(part["loose_offset_m"][2], 0.0)
                        self.assertLess(part["attachment"]["translation_m"][2] + part["loose_offset_m"][2], part["attachment"]["translation_m"][2])
                    elif part["slot"] == "rear_bumper":
                        self.assertGreater(part["loose_offset_m"][2], 0.0)
                        self.assertGreater(part["attachment"]["translation_m"][2] + part["loose_offset_m"][2], part["attachment"]["translation_m"][2])
                    mesh = cosmetic_parts.read_obj(self.output / Path(part["path"]))
                    self.assertEqual(mesh["materials"], {"body"})
                    self.assertTrue(cosmetic_parts.single_convex_component(mesh))
                    self.assertEqual(cosmetic_parts.welded_component_count(mesh), 1)
                    if part["slot"] != "rear_wing":
                        self.assertIn(part["mounting_surface"], ("closed_rear_cap", "closed_front_cap"))

    def test_wing_presence_matches_recipe(self) -> None:
        expected = {"car.slidewinder", "car.arrowhead"}
        actual = {car["asset_id"] for car in self.manifest["cars"] if "rear_wing" in car["part_slots"]}
        self.assertEqual(actual, expected)

    def test_attachment_mutation_is_rejected(self) -> None:
        output = self.copy_output("bad-attachment")
        manifest = json.loads((output / "manifest.json").read_text())
        translation = manifest["cars"][0]["lods"][0]["parts"][0]["attachment"]["translation_m"]
        translation[2] += 0.01
        self.rewrite_manifest(output, manifest)
        with self.assertRaisesRegex(cosmetic_parts.CosmeticGenerationError, "per-part geometry mismatch"):
            cosmetic_parts.validate_output(output, self.repo_root)

    def test_missing_part_is_rejected(self) -> None:
        output = self.copy_output("missing-part")
        manifest = json.loads((output / "manifest.json").read_text())
        relative = Path(manifest["cars"][0]["lods"][0]["parts"][0]["path"])
        (output / relative).unlink()
        with self.assertRaisesRegex(cosmetic_parts.CosmeticGenerationError, "missing or non-regular"):
            cosmetic_parts.validate_output(output, self.repo_root)

    def test_nonfinite_vertex_is_rejected(self) -> None:
        output = self.copy_output("nonfinite")
        manifest = json.loads((output / "manifest.json").read_text())
        relative = Path(manifest["cars"][0]["lods"][0]["parts"][0]["path"])
        path = output / relative
        lines = path.read_text().splitlines()
        vertex_index = next(index for index, line in enumerate(lines) if line.startswith("v "))
        fields = lines[vertex_index].split()
        lines[vertex_index] = "v nan " + " ".join(fields[2:])
        path.write_text("\n".join(lines) + "\n")
        with self.assertRaisesRegex(cosmetic_parts.CosmeticGenerationError, "nonfinite vertex"):
            cosmetic_parts.validate_output(output, self.repo_root)

    def test_slot_removal_is_rejected(self) -> None:
        output = self.copy_output("missing-slot")
        manifest = json.loads((output / "manifest.json").read_text())
        manifest["cars"][0]["lods"][0]["parts"].pop()
        self.rewrite_manifest(output, manifest)
        with self.assertRaisesRegex(cosmetic_parts.CosmeticGenerationError, "slot order mismatch"):
            cosmetic_parts.validate_output(output, self.repo_root)

    def test_budget_mutation_is_rejected(self) -> None:
        output = self.copy_output("bad-budget")
        manifest = json.loads((output / "manifest.json").read_text())
        manifest["cars"][0]["lods"][0]["assembly"]["triangle_count"] += 1
        self.rewrite_manifest(output, manifest)
        with self.assertRaisesRegex(cosmetic_parts.CosmeticGenerationError, "triangle.*count mismatch"):
            cosmetic_parts.validate_output(output, self.repo_root)

    def test_open_part_surface_is_rejected(self) -> None:
        output = self.copy_output("open-part")
        manifest = json.loads((output / "manifest.json").read_text())
        part = manifest["cars"][0]["lods"][0]["parts"][0]
        relative = Path(part["path"])
        path = output / relative
        lines = path.read_text().splitlines()
        face_index = next(index for index, line in enumerate(lines) if line.startswith("f "))
        del lines[face_index]
        path.write_text("\n".join(lines) + "\n")
        part["sha256"] = base.sha256_file(path)
        part["triangle_count"] -= 1
        self.rewrite_manifest(output, manifest)
        with self.assertRaisesRegex(cosmetic_parts.CosmeticGenerationError, "single closed convex"):
            cosmetic_parts.validate_output(output, self.repo_root)

    def test_malformed_obj_controls_fail_closed(self) -> None:
        mutations = (
            ("v foo 0 0\n", "invalid vertex number"),
            ("v 0 0\n", "invalid vertex field count"),
            ("v 0 0 0 1\n", "invalid vertex field count"),
            ("vn foo 0 0\n", "invalid normal number"),
            ("usemtl\n", "invalid material field count"),
            ("f 1//² 2//1 3//1\n", "invalid face index"),
        )
        for mutation, message in mutations:
            with self.subTest(mutation=mutation):
                output = self.copy_output("malformed-" + str(len(list(Path(self.temporary.name).iterdir()))))
                manifest = json.loads((output / "manifest.json").read_text())
                part = manifest["cars"][0]["lods"][0]["parts"][0]
                path = output / Path(part["path"])
                original = path.read_text()
                if mutation.startswith("f "):
                    lines = original.splitlines()
                    face_index = next(index for index, line in enumerate(lines) if line.startswith("f "))
                    lines[face_index] = mutation.strip()
                    path.write_text("\n".join(lines) + "\n")
                else:
                    path.write_text(mutation + original)
                with self.assertRaisesRegex(cosmetic_parts.CosmeticGenerationError, message):
                    cosmetic_parts.validate_output(output, self.repo_root)

    def test_validate_main_returns_two_for_malformed_obj(self) -> None:
        output = self.copy_output("main-malformed")
        manifest = json.loads((output / "manifest.json").read_text())
        path = output / Path(manifest["cars"][0]["lods"][0]["parts"][0]["path"])
        path.write_text(path.read_text().replace("v ", "v foo ", 1))
        stderr = io.StringIO()
        with redirect_stderr(stderr):
            result = cosmetic_parts.main(["--repo-root", str(self.repo_root), "--output", str(output), "--validate"])
        self.assertEqual(result, 2)
        self.assertIn("cosmetic-part-generator:", stderr.getvalue())

    def test_output_paths_are_output_relative(self) -> None:
        for car in self.manifest["cars"]:
            for lod in car["lods"]:
                self.assertFalse(Path(lod["body_path"]).is_absolute())
                self.assertNotIn("..", Path(lod["body_path"]).parts)
                for part in lod["parts"]:
                    self.assertFalse(Path(part["path"]).is_absolute())
                    self.assertNotIn("..", Path(part["path"]).parts)
                    self.assertEqual(Path(part["path"]).parent, Path(part["debris_mesh"]).parent)

    def test_stale_files_are_removed_on_success(self) -> None:
        output = self.copy_output("stale")
        (output / "STALE.txt").write_text("stale")
        cosmetic_parts.generate(output, self.repo_root)
        self.assertFalse((output / "STALE.txt").exists())
        cosmetic_parts.validate_output(output, self.repo_root)

    def test_generation_failure_preserves_existing_output(self) -> None:
        output = self.copy_output("preserved")
        before = {path.relative_to(output): path.read_bytes() for path in output.rglob("*") if path.is_file()}

        def fail_after_write(staging: Path, repo_root: Path) -> dict:
            (staging / "PARTIAL.txt").write_text("partial")
            raise cosmetic_parts.CosmeticGenerationError("injected failure")

        with mock.patch.object(cosmetic_parts, "_generate_staging", side_effect=fail_after_write):
            with self.assertRaisesRegex(cosmetic_parts.CosmeticGenerationError, "injected failure"):
                cosmetic_parts.generate(output, self.repo_root)
        after = {path.relative_to(output): path.read_bytes() for path in output.rglob("*") if path.is_file()}
        self.assertEqual(after, before)
        self.assertFalse(list(output.parent.glob(f".{output.name}.staging-*")))

    def test_publish_failure_rolls_back_existing_output(self) -> None:
        output = self.copy_output("rollback")
        sentinel = output / "sentinel.txt"
        sentinel.write_text("keep")
        real_replace = cosmetic_parts.os.replace

        def fail_publish(source: Path, destination: Path) -> None:
            if ".staging-" in source.name and destination.resolve() == output.resolve():
                raise OSError("injected publish failure")
            real_replace(source, destination)

        with mock.patch.object(cosmetic_parts.os, "replace", side_effect=fail_publish):
            with self.assertRaisesRegex(cosmetic_parts.CosmeticGenerationError, "injected publish failure"):
                cosmetic_parts.generate(output, self.repo_root)
        self.assertEqual(sentinel.read_text(), "keep")
        self.assertFalse(list(output.parent.glob(f".{output.name}.staging-*")))
        self.assertFalse(list(output.parent.glob(f".{output.name}.backup-*")))

    def test_extra_output_file_is_rejected(self) -> None:
        output = self.copy_output("extra")
        (output / "STALE.txt").write_text("stale")
        with self.assertRaisesRegex(cosmetic_parts.CosmeticGenerationError, "output file set mismatch"):
            cosmetic_parts.validate_output(output, self.repo_root)

    def test_unsafe_output_location_is_rejected(self) -> None:
        for output in (self.repo_root, self.repo_root / "assets/cars/starter", self.repo_root / "assets"):
            with self.subTest(output=output):
                with self.assertRaises(cosmetic_parts.CosmeticGenerationError):
                    cosmetic_parts.validate_output_location(output, self.repo_root)

    def test_manifest_release_and_hash_mutations_are_rejected(self) -> None:
        for field in ("release", "geometry_hash", "debris"):
            with self.subTest(field=field):
                output = self.copy_output("manifest-" + field)
                manifest = json.loads((output / "manifest.json").read_text())
                if field == "release":
                    manifest["cars"][0]["release_inclusion"] = True
                elif field == "geometry_hash":
                    manifest["cars"][0]["lods"][0]["assembly_geometry_sha256"] = "sha256:wrong"
                else:
                    manifest["cars"][0]["lods"][0]["parts"][0]["debris_mesh"] = "wrong.obj"
                self.rewrite_manifest(output, manifest)
                with self.assertRaises(cosmetic_parts.CosmeticGenerationError):
                    cosmetic_parts.validate_output(output, self.repo_root)

    def test_tolerant_geometry_match_has_a_real_tolerance(self) -> None:
        key = (((0.0, 0.0, 0.0), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0)), "body")
        shifted = (((0.000001, 0.0, 0.0), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0)), "body")
        self.assertTrue(cosmetic_parts.geometry_matches(cosmetic_parts.Counter([shifted]), cosmetic_parts.Counter([key])))
        self.assertFalse(cosmetic_parts.geometry_matches(cosmetic_parts.Counter([key]), cosmetic_parts.Counter([shifted]), tolerance=1e-8))
        self.assertFalse(cosmetic_parts.geometry_matches(cosmetic_parts.Counter([key]), cosmetic_parts.Counter([shifted]), tolerance=1e-7))

    def test_geometry_match_preserves_duplicate_multiplicity(self) -> None:
        key = (((0.0, 0.0, 0.0), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0)), "body")
        self.assertTrue(cosmetic_parts.geometry_matches(cosmetic_parts.Counter([key, key]), cosmetic_parts.Counter([key, key])))
        self.assertFalse(cosmetic_parts.geometry_matches(cosmetic_parts.Counter([key, key]), cosmetic_parts.Counter([key])))
        self.assertFalse(cosmetic_parts.geometry_matches(cosmetic_parts.Counter([key]), cosmetic_parts.Counter([key, key])))

    def test_welded_manifold_rejects_bowtie_vertex(self) -> None:
        tetrahedron = [((0.0, 0.0, 0.0), (0.0, 1.0, 0.0), (1.0, 0.0, 0.0)), ((0.0, 0.0, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0)), ((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0)), ((1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0))]
        second = [tuple((point[0] - 2.0 if point != (0.0, 0.0, 0.0) else point[0], point[1], point[2]) for point in face) for face in tetrahedron]
        mesh = {"faces": [(points, "body") for points in tetrahedron + second]}
        self.assertTrue(cosmetic_parts.coordinate_welded_manifold({"faces": [(points, "body") for points in tetrahedron]}))
        self.assertFalse(cosmetic_parts.coordinate_welded_manifold(mesh))

    def test_invalid_normal_is_rejected(self) -> None:
        output = self.copy_output("invalid-normal")
        manifest = json.loads((output / "manifest.json").read_text())
        part = manifest["cars"][0]["lods"][0]["parts"][0]
        relative = Path(part["path"])
        path = output / relative
        lines = path.read_text().splitlines()
        normal_index = next(index for index, line in enumerate(lines) if line.startswith("vn "))
        lines[normal_index] = "vn 0.00000000 0.00000000 0.00000000"
        path.write_text("\n".join(lines) + "\n")
        part["sha256"] = base.sha256_file(path)
        self.rewrite_manifest(output, manifest)
        with self.assertRaisesRegex(cosmetic_parts.CosmeticGenerationError, "invalid unit normal"):
            cosmetic_parts.validate_output(output, self.repo_root)

    def test_winding_normal_mismatch_is_rejected(self) -> None:
        output = self.copy_output("bad-winding")
        manifest = json.loads((output / "manifest.json").read_text())
        part = manifest["cars"][0]["lods"][0]["parts"][0]
        relative = Path(part["path"])
        path = output / relative
        lines = path.read_text().splitlines()
        face_index = next(index for index, line in enumerate(lines) if line.startswith("f "))
        fields = lines[face_index].split()
        fields[1], fields[2] = fields[2], fields[1]
        lines[face_index] = " ".join(fields)
        path.write_text("\n".join(lines) + "\n")
        part["sha256"] = base.sha256_file(path)
        self.rewrite_manifest(output, manifest)
        with self.assertRaisesRegex(cosmetic_parts.CosmeticGenerationError, "normal/winding mismatch"):
            cosmetic_parts.validate_output(output, self.repo_root)


if __name__ == "__main__":
    unittest.main()

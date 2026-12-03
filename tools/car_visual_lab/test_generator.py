#!/usr/bin/env python3
"""Standard-library regression tests for the starter-car visual generator."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import generate


class GeneratorTests(unittest.TestCase):
    def setUp(self) -> None:
        self.repo_root = Path(__file__).resolve().parents[2]
        self.temporary = tempfile.TemporaryDirectory()
        self.output = Path(self.temporary.name) / "generated"
        generate.generate(self.output, self.repo_root)
        self.manifest = json.loads((self.output / "manifest.json").read_text())

    def tearDown(self) -> None:
        self.temporary.cleanup()

    def test_counts_bounds_hashes_and_targets(self) -> None:
        self.assertEqual(len(self.manifest["cars"]), 12)
        self.assertEqual([car["display_name"] for car in self.manifest["cars"]][3:5], ["Trailbox", "Longshot"])
        for car in self.manifest["cars"]:
            dims = car["declared_dimensions"]
            expected_size = [dims["width_m"], dims["height_m"], dims["length_m"]]
            previous_count = None
            for lod in car["lods"]:
                path = self.output / Path(car["lods"][lod["lod"]]["path"]).relative_to("assets/cars/starter")
                self.assertEqual(generate.sha256_file(path), lod["sha256"])
                low, high = lod["target_triangle_range"]
                self.assertGreaterEqual(lod["triangle_count"], low)
                self.assertLessEqual(lod["triangle_count"], high)
                self.assertEqual(sum(lod["material_triangle_counts"].values()), lod["triangle_count"])
                self.assertEqual(lod["material_count"], 4)
                for actual, expected in zip(lod["bounds"]["size"], expected_size):
                    self.assertAlmostEqual(actual, expected, delta=0.01)
                self.assertAlmostEqual(lod["bounds"]["min"][1], 0.0, delta=0.01)
                self.assertAlmostEqual(lod["bounds"]["min"][2], -dims["length_m"] / 2, delta=0.01)
                if previous_count is not None:
                    self.assertGreater(previous_count, lod["triangle_count"])
                previous_count = lod["triangle_count"]

    def test_deterministic_and_recipe_outputs(self) -> None:
        second = Path(self.temporary.name) / "second"
        generate.generate(second, self.repo_root)
        first_files = sorted(path.relative_to(self.output) for path in self.output.rglob("*") if path.is_file())
        second_files = sorted(path.relative_to(second) for path in second.rglob("*") if path.is_file())
        self.assertEqual(first_files, second_files)
        for relative in first_files:
            self.assertEqual((self.output / relative).read_bytes(), (second / relative).read_bytes())
        for slug in [Path(car["visual_recipe"]["path"]).parent.name for car in self.manifest["cars"]]:
            source = self.repo_root / "assets/cars/starter" / slug / "visual_recipe.json"
            emitted = self.output / slug / "visual_recipe.json"
            self.assertEqual(source.read_bytes(), emitted.read_bytes())

    def test_distinct_silhouettes_and_rally_wing(self) -> None:
        recipes = {}
        for slug in ("comet", "slidewinder", "sparrow"):
            recipes[slug] = json.loads((self.output / slug / "visual_recipe.json").read_text())
        self.assertEqual(recipes["comet"]["style"]["silhouette"], "balanced_wedge")
        self.assertEqual(recipes["slidewinder"]["style"]["silhouette"], "boxy_rally_with_rear_wing")
        self.assertEqual(recipes["sparrow"]["style"]["silhouette"], "compact_rounded_hatch")
        self.assertTrue(recipes["slidewinder"]["style"]["wing"]["enabled"])
        self.assertNotIn("wing", recipes["comet"]["style"])
        self.assertNotIn("wing", recipes["sparrow"]["style"])

    def test_starter_bytes_preserved(self) -> None:
        expected = {
            "comet": ["b67499d60ac14d5985ca31a1d83f24f04de106d35054d71cb17e5c3adbadf509", "daafe3174cc3d28e1d0b39ea32d5b3173e443c32d7212bf20187a07ed859d7af", "c7cf563aaa80ace984c306994d4872e081b1695d9c7fd82a66e1165596a19820"],
            "slidewinder": ["6a250330f4c2566ceca07a05597d950d38ede5f0ff5979fe3b54e0327682be70", "00a2b54c0cff81aba8b9f3cf8c34679e85a0a785bbca38765855efbab0670568", "7b17cfc4fc1aa5a6753e0467126a11ffcd41acabd79f47fcb54b661a3e0b122b"],
            "sparrow": ["59b3b334ebb14001b1998ce64dd774af8ec8aeb744cdedcf38ec309b4c09a668", "3a23be61c25974c4d2480eb70e904d28593ac4c85282c006ec5421ad9692eb9d", "212a077479747b24ea2400c46652393e7b1ee4c14786728674ce29ae6e51365c"],
        }
        for slug, hashes in expected.items():
            for lod, digest in enumerate(hashes):
                self.assertEqual(generate.sha256_file(self.output / slug / f"{slug}_lod{lod}.obj"), "sha256:" + digest)

    def test_new_car_dimensions_and_axle_geometry(self) -> None:
        expected = {"trailbox": (4.05, 1.83, 1.52, 2.56), "longshot": (4.62, 1.98, 1.32, 2.76)}
        for slug, (length, width, height, wheelbase) in expected.items():
            recipe = json.loads((self.output / slug / "visual_recipe.json").read_text())
            self.assertEqual(tuple(recipe["dimensions"][key] for key in ("length_m", "width_m", "height_m", "wheelbase_m")), (length, width, height, wheelbase))
            car = next(car for car in self.manifest["cars"] if car["display_name"].lower() == slug)
            axle = car["axle_geometry"]
            self.assertAlmostEqual(axle["front_axle_z_m"], -wheelbase / 2)
            self.assertAlmostEqual(axle["rear_axle_z_m"], wheelbase / 2)
            radius = height * recipe["style"]["wheels"]["radius_ratio"]
            self.assertAlmostEqual(axle["wheel_center_y_m"], radius)
            self.assertAlmostEqual(axle["wheel_outer_x_m"], width / 2)
            self.assertAlmostEqual(axle["ground_contact_y_m"], 0.0)

    def test_new_car_tire_contacts_match_declared_axles(self) -> None:
        for slug in ("trailbox", "longshot"):
            car = next(car for car in self.manifest["cars"] if car["display_name"].lower() == slug)
            path = self.output / slug / f"{slug}_lod0.obj"
            vertices = []
            tire_faces = []
            material = None
            for line in path.read_text().splitlines():
                fields = line.split()
                if not fields:
                    continue
                if fields[0] == "v":
                    vertices.append(tuple(map(float, fields[1:4])))
                elif fields[0] == "usemtl":
                    material = fields[1]
                elif fields[0] == "f" and material == "tire":
                    tire_faces.extend(int(field.split("//")[0]) - 1 for field in fields[1:])
            points = {vertices[index] for index in tire_faces}
            contacts = {}
            for point in points:
                if abs(point[1]) < 1e-6:
                    contacts.setdefault(round(point[2], 6), set()).add(round(point[0], 6))
            self.assertEqual(len(contacts), 2)
            self.assertTrue(any(abs(abs(point[0]) - car["declared_dimensions"]["width_m"] / 2) <= 0.001 for point in points))
            for z in contacts:
                self.assertAlmostEqual(abs(z), car["declared_dimensions"]["wheelbase_m"] / 2, delta=0.001)

    def test_new_car_silhouettes_are_distinct(self) -> None:
        recipes = {slug: json.loads((self.output / slug / "visual_recipe.json").read_text()) for slug in ("comet", "slidewinder", "sparrow", "trailbox", "longshot")}
        self.assertEqual(recipes["trailbox"]["style"]["silhouette"], "upright_rally_hatch")
        self.assertEqual(recipes["longshot"]["style"]["silhouette"], "broad_muscle_coupe")
        self.assertGreater(recipes["trailbox"]["style"]["cabin"]["rear_z_ratio"] - recipes["trailbox"]["style"]["cabin"]["front_z_ratio"], recipes["longshot"]["style"]["cabin"]["rear_z_ratio"] - recipes["longshot"]["style"]["cabin"]["front_z_ratio"])
        self.assertGreater(recipes["trailbox"]["style"]["body_roundness"], 0.0)
        self.assertEqual(recipes["trailbox"]["style"]["body_roundness"], 0.055)

    def test_mismatched_dimensions_are_refused(self) -> None:
        recipe_path = self.repo_root / "assets/cars/starter/comet/visual_recipe.json"
        handling_path = self.repo_root / "content/cars/starter/comet.json"
        recipe = json.loads(recipe_path.read_text())
        handling = json.loads(handling_path.read_text())
        recipe["dimensions"]["length_m"] += 0.1
        with self.assertRaises(generate.GenerationError):
            generate.validate_recipe(recipe, handling, recipe_path, Path("content/cars/starter/comet.json"))


if __name__ == "__main__":
    unittest.main()

#!/usr/bin/env python3
"""Contract tests for roadstorm.course_scenery.v1 (standard library only)."""
import copy
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import validate_course_scenery as checker  # noqa: E402

ROOT = checker.DEFAULT_ROOT
SCENERY = ROOT / "content/courses/scenery"
SLUGS = ["riviera_run", "alpine_switchback", "emerald_rally", "canyon_voltage", "metro_sunset", "stormpeak_finale"]


def context():
    schema = json.loads(checker.SCHEMA_PATH.read_text(encoding="utf-8"))
    return schema, checker.load_design_courses(ROOT), checker.load_display_names(ROOT)


class CourseSceneryContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        missing = [slug for slug in SLUGS if not (SCENERY / (slug + ".json")).is_file()]
        if missing:
            raise AssertionError("required scenery recipes are absent: %s" % missing)
        cls.schema, cls.design, cls.names = context()
        cls.riviera_text = (SCENERY / "riviera_run.json").read_text(encoding="utf-8")
        cls.riviera = json.loads(cls.riviera_text)

    def check_text(self, text, slug="riviera_run"):
        return checker.validate_text(text, SCENERY / (slug + ".json"), ROOT, self.schema, self.design, self.names)

    def assert_refused(self, mutate, code):
        document = copy.deepcopy(self.riviera)
        mutate(document)
        findings, digest = self.check_text(json.dumps(document, indent=2))
        codes = [found[0] for found in findings]
        self.assertIn(code, codes, "expected %s, got %s" % (code, findings))
        self.assertIsNone(digest)

    def test_all_six_recipes_pass(self):
        for slug in SLUGS:
            with self.subTest(slug=slug):
                findings, digest = self.check_text((SCENERY / (slug + ".json")).read_text(encoding="utf-8"), slug)
                self.assertEqual(findings, [])
                self.assertRegex(digest, "^[0-9a-f]{64}$")

    def test_each_recipe_lists_three_game_design_set_pieces(self):
        for slug in SLUGS:
            document = json.loads((SCENERY / (slug + ".json")).read_text(encoding="utf-8"))
            pieces, palette = self.design[self.names[document["course_id"]]]
            self.assertEqual(len(pieces), 3)
            self.assertEqual([piece["design_text"] for piece in document["set_pieces"]], pieces)
            self.assertEqual(document["environment"]["palette_keywords"], palette)

    def test_canonical_hash_is_deterministic_and_key_order_free(self):
        first = self.check_text(self.riviera_text)[1]
        second = self.check_text(self.riviera_text)[1]
        self.assertEqual(first, second)
        reordered = json.dumps(dict(reversed(list(self.riviera.items()))), indent=None)
        self.assertEqual(self.check_text(reordered)[1], first)

    def test_canonical_numbers(self):
        self.assertEqual(checker.canonical_number(16.0), "16")
        self.assertEqual(checker.canonical_number(0.25), "0.25")
        self.assertEqual(checker.canonical_number(-0.000001), "-0.000001")
        self.assertEqual(checker.canonical_number(0.0000001), "0")
        self.assertEqual(checker.canonical_json({"b": [True, "a\"b"], "a": 1}), '{"a":1,"b":[true,"a\\"b"]}')

    def test_unknown_top_level_key(self):
        self.assert_refused(lambda d: d.update(scenery_mood="sunny"), "schema")

    def test_unknown_landmark_key(self):
        self.assert_refused(lambda d: d["landmarks"][0].update(colour="blue"), "schema")

    def test_unknown_generator_option(self):
        self.assert_refused(lambda d: d["generator_overrides"][1]["options"].update(tree_colour=1.0), "schema")

    def test_selection_option_is_not_overridable(self):
        self.assert_refused(lambda d: d["generator_overrides"][2]["options"].update(cliff_section_ids="x"), "schema")

    def test_out_of_range_fraction(self):
        self.assert_refused(lambda d: d["landmarks"][0]["range"]["to"].update(fraction=1.5), "schema")

    def test_negative_absolute_station(self):
        self.assert_refused(lambda d: d["race_layout"]["gates"]["anchors"].append({"station_m": -5.0}), "schema")

    def test_stale_section_reference(self):
        self.assert_refused(lambda d: d["landmarks"][0]["range"]["from"].update(section_id="riviera.99_removed"),
                            "stale-reference")

    def test_stale_grid_section(self):
        self.assert_refused(lambda d: d["race_layout"]["grid"].update(section_id="riviera.99_grid"), "stale-reference")

    def test_duplicate_record_id(self):
        self.assert_refused(lambda d: d["spectacles"][0].update(spectacle_id="riviera.lm.beach"), "duplicate-id")

    def test_two_set_pieces(self):
        self.assert_refused(lambda d: d["set_pieces"].pop(), "schema")

    def test_set_piece_text_must_match_game_design(self):
        self.assert_refused(lambda d: d["set_pieces"][1].update(design_text="aircraft crossing above a bridge"),
                            "design-mismatch")

    def test_palette_words_must_match_game_design(self):
        self.assert_refused(lambda d: d["environment"]["palette_keywords"].__setitem__(2, "violet"), "design-mismatch")

    def test_set_piece_unknown_member(self):
        self.assert_refused(lambda d: d["set_pieces"][0]["landmark_ids"].append("riviera.lm.missing"),
                            "unknown-record-reference")

    def test_member_in_two_set_pieces(self):
        self.assert_refused(lambda d: d["set_pieces"][1]["landmark_ids"].append("riviera.lm.beach"), "set-piece")

    def test_camera_target_must_exist(self):
        self.assert_refused(lambda d: d["camera_hints"][0].update(target_id="riviera.sp.missing"),
                            "unknown-record-reference")

    def test_lod_distances_increase(self):
        self.assert_refused(lambda d: d["landmarks"][0].update(lod_distances_m=[600.0, 180.0, 2400.0]), "lod-order")

    def test_fog_order(self):
        self.assert_refused(lambda d: d["environment"]["fog"].update(end_m=500.0), "fog-order")

    def test_grid_needs_eight_slots(self):
        self.assert_refused(lambda d: d["race_layout"]["grid"].update(rows=3), "grid-slots")

    def test_tracking_is_helicopter_only(self):
        def mutate(document):
            document["spectacles"][2].update(mode="tracking")
            document["spectacles"][2].pop("duration_s")
        self.assert_refused(mutate, "schema")

    def test_mode_keys_are_exclusive(self):
        self.assert_refused(lambda d: d["spectacles"][0].update(cooldown_s=5.0), "schema")

    def test_overhead_landmark_needs_clearance(self):
        self.assert_refused(lambda d: d["landmarks"][3].pop("clearance_m"), "schema")

    def test_roadside_landmark_refuses_clearance(self):
        self.assert_refused(lambda d: d["landmarks"][0].update(clearance_m=8.0), "schema")

    def test_zero_exposure_shift(self):
        self.assert_refused(lambda d: d["camera_hints"][2].update(exposure_ev=0.0), "exposure-zero")

    def test_course_file_mismatch(self):
        findings, _ = self.check_text(self.riviera_text, "alpine_switchback")
        self.assertIn("course-file-mismatch", [code for code, _ in findings])

    def test_duplicate_json_key(self):
        text = self.riviera_text.replace('"status": "provisional",', '"status": "provisional",\n  "status": "stub",', 1)
        self.assertEqual(self.check_text(text)[0][0][0], "invalid-json")

    def test_nonfinite_constant(self):
        text = self.riviera_text.replace('"height_m": 3.0', '"height_m": NaN', 1)
        self.assertEqual(self.check_text(text)[0][0][0], "invalid-json")

    def test_exponent_spelling(self):
        text = self.riviera_text.replace('"height_m": 3.0', '"height_m": 3e0', 1)
        self.assertEqual(self.check_text(text)[0][0][0], "number-spelling")

    def test_seven_fractional_digits(self):
        text = self.riviera_text.replace('"height_m": 3.0', '"height_m": 3.0000001', 1)
        self.assertEqual(self.check_text(text)[0][0][0], "number-spelling")

    def test_missing_recipe_fails_loudly(self):
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            for relative in ("docs/GAME_DESIGN.md", "content/courses/catalog.json"):
                (root / relative).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(ROOT / relative, root / relative)
            self.assertEqual(checker.main(["--root", str(root)]), 2)


if __name__ == "__main__":
    unittest.main()

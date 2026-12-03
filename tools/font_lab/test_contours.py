#!/usr/bin/env python3
"""Regressions for the contour-validity gate and the repaired UI font."""
from __future__ import annotations

import copy
import io
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from fontTools.ttLib import TTFont

LAB = Path(__file__).resolve().parent
PROJECT = LAB.parents[1]
sys.path.insert(0, str(LAB))

from generate_font import build_font  # noqa: E402
from validate_contours import validate_font_bytes, validate_glyph  # noqa: E402

FONT = PROJECT / "assets/fonts/roadstorm_ui.ttf"
RECIPES = PROJECT / "assets/fonts/roadstorm_ui_glyphs.json"
VALIDATOR = LAB / "validate_contours.py"
GENERATOR = LAB / "generate_font.py"

# Verbatim recipes of the malformed glyphs at 3e3061f (font 1.000). The m
# polygon joins two n shapes with a diagonal jump through its counter, so it
# rendered like "rn"; the G bar is a self-crossing polygon detached from the
# bowl, so "GRIP" rendered like "C-RIP".
HEAD_M = {
    "advance": 900,
    "contours": [{"points": [
        [80, 0], [80, 500], [215, 500], [215, 420], [265, 475], [335, 500], [390, 480], [430, 425],
        [450, 350], [450, 0], [315, 0], [315, 345], [300, 390], [270, 410], [240, 390], [225, 350],
        [225, 0], [90, 0], [520, 500], [650, 500], [650, 420], [700, 475], [770, 500], [825, 480],
        [865, 425], [885, 350], [885, 0], [750, 0], [750, 345], [735, 390], [705, 410], [675, 390],
        [660, 350], [660, 0], [450, 0],
    ]}],
}
HEAD_G = {
    "advance": 820,
    "contours": [
        {"points": [
            [584, 637], [494, 684], [396, 700], [298, 682], [210, 632], [140, 554], [95, 457], [80, 350],
            [95, 243], [140, 146], [210, 68], [298, 18], [396, 0], [494, 16], [584, 63], [520, 153],
            [462, 121], [397, 110], [333, 122], [275, 157], [229, 210], [200, 276], [190, 350], [200, 424],
            [229, 490], [275, 543], [333, 578], [397, 590], [462, 579], [520, 547],
        ]},
        {"points": [
            [430, 300], [790, 300], [790, 410], [625, 410], [625, 320], [715, 320], [715, 390], [565, 390],
            [565, 210], [430, 210],
        ]},
    ],
}


def font_bytes_for(glyphs: dict[str, dict]) -> bytes:
    return build_font({"glyphs": glyphs})[0]


def write_head_defect_font(path: str | Path) -> None:
    """Write a two-glyph font from the 3e3061f m and G recipes (negative control)."""
    Path(path).write_bytes(font_bytes_for({"m": HEAD_M, "G": HEAD_G}))


def rectangle(x0: float, y0: float, x1: float, y1: float, *, clockwise: bool = True) -> list:
    points = [(x0, y0), (x0, y1), (x1, y1), (x1, y0)]
    if not clockwise:
        points.reverse()
    recording = [("moveTo", (points[0],))]
    recording.extend(("lineTo", (point,)) for point in points[1:])
    recording.append(("closePath", ()))
    return recording


def kinds(report) -> set[str]:
    return {finding["kind"] for finding in report.findings}


def check(recording: list, *, advance: int = 600, lsb: int | None = None):
    xs = [point[0] for _, arguments in recording for point in arguments]
    return validate_glyph(
        "x",
        "x",
        recording,
        advance=advance,
        left_side_bearing=round(min(xs)) if lsb is None else lsb,
        ascender=800,
        descender=-200,
    )


class HeadDefectTests(unittest.TestCase):
    def test_head_m_and_g_fail(self) -> None:
        report = validate_font_bytes(font_bytes_for({"m": HEAD_M, "G": HEAD_G}))
        self.assertEqual(report["status"], "fail")
        self.assertEqual(sorted(report["failing_characters"]), ["G", "m"])
        self.assertIn("m", report["failing_by_kind"]["self_intersection"])
        self.assertIn("m", report["failing_by_kind"]["counter_crossing_jump"])
        self.assertIn("G", report["failing_by_kind"]["self_intersection"])

    def test_cli_rejects_head_defects(self) -> None:
        with tempfile.TemporaryDirectory(prefix="font-contours-") as scratch:
            path = Path(scratch) / "head-defects.ttf"
            write_head_defect_font(path)
            result = subprocess.run(
                [sys.executable, str(VALIDATOR), "--font", str(path), "--json"],
                text=True,
                capture_output=True,
                check=False,
            )
        self.assertEqual(result.returncode, 1, result.stderr)
        report = json.loads(result.stdout)
        self.assertEqual(sorted(report["failing_characters"]), ["G", "m"])

    def test_generator_refuses_head_m(self) -> None:
        recipe = json.loads(RECIPES.read_text(encoding="utf-8"))
        recipe["glyphs"]["m"] = copy.deepcopy(HEAD_M)
        with tempfile.TemporaryDirectory(prefix="font-contours-") as scratch:
            root = Path(scratch)
            (root / "glyphs.json").write_text(json.dumps(recipe), encoding="utf-8")
            result = subprocess.run(
                [
                    sys.executable, str(GENERATOR),
                    "--glyphs", str(root / "glyphs.json"),
                    "--output", str(root / "font.ttf"),
                    "--manifest", str(root / "manifest.json"),
                ],
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertFalse((root / "font.ttf").exists())
        self.assertEqual(result.returncode, 1)
        self.assertIn("contour validation failed for 'm'", result.stderr)


class CommittedFontTests(unittest.TestCase):
    def test_committed_font_passes(self) -> None:
        report = validate_font_bytes(FONT.read_bytes())
        self.assertEqual(report["status"], "pass", json.dumps(report["glyphs"], indent=2, ensure_ascii=False))

    def test_committed_font_maps_quotation_mark(self) -> None:
        with TTFont(io.BytesIO(FONT.read_bytes())) as font:
            self.assertIn(0x22, font.getBestCmap())

    def test_repaired_recipes_pass_in_isolation(self) -> None:
        glyphs = json.loads(RECIPES.read_text(encoding="utf-8"))["glyphs"]
        selected = {character: glyphs[character] for character in "mGSgbt\""}
        report = validate_font_bytes(font_bytes_for(selected))
        self.assertEqual(report["status"], "pass", json.dumps(report["glyphs"], indent=2))


class SyntheticGlyphTests(unittest.TestCase):
    def test_simple_rectangle_passes(self) -> None:
        self.assertFalse(check(rectangle(80, 0, 220, 700)).failed)

    def test_counter_clockwise_ink_is_an_orientation_failure(self) -> None:
        self.assertEqual(kinds(check(rectangle(80, 0, 220, 700, clockwise=False))), {"orientation"})

    def test_outline_beyond_advance_fails(self) -> None:
        self.assertIn("out_of_advance", kinds(check(rectangle(80, 0, 640, 700), advance=600)))

    def test_left_side_bearing_mismatch_fails(self) -> None:
        self.assertIn("out_of_advance", kinds(check(rectangle(80, 0, 220, 700), lsb=60)))

    def test_outline_beyond_descender_fails(self) -> None:
        self.assertIn("out_of_advance", kinds(check(rectangle(80, -260, 220, 700))))

    def test_overlapping_ink_contours_are_allowed(self) -> None:
        report = check(rectangle(200, 0, 330, 700) + rectangle(60, 400, 470, 490))
        self.assertFalse(report.failed, report.findings)
        self.assertEqual(report.allowed_outer_overlaps, 1)

    def test_hole_sharing_an_edge_with_a_stem_is_allowed(self) -> None:
        bowl = rectangle(100, 0, 500, 500)
        counter = rectangle(200, 100, 420, 400, clockwise=False)
        stem = rectangle(420, 0, 540, 700)
        self.assertFalse(check(bowl + counter + stem).failed)

    def test_ink_inside_a_counter_fails(self) -> None:
        bowl = rectangle(100, 0, 500, 500)
        counter = rectangle(200, 100, 400, 400, clockwise=False)
        bar = rectangle(150, 220, 450, 280)
        self.assertIn("counter_crossing", kinds(check(bowl + counter + bar)))

    def test_island_fully_inside_a_counter_fails(self) -> None:
        bowl = rectangle(100, 0, 500, 500)
        counter = rectangle(200, 100, 400, 400, clockwise=False)
        island = rectangle(260, 200, 340, 300)
        self.assertIn("counter_crossing", kinds(check(bowl + counter + island)))

    def test_counter_outside_any_ink_fails(self) -> None:
        stray = rectangle(100, 0, 300, 300, clockwise=False)
        self.assertIn("orientation", kinds(check(stray)))

    def test_zero_width_spike_fails(self) -> None:
        recording = [
            ("moveTo", ((80, 0),)),
            ("lineTo", ((80, 700),)),
            ("lineTo", ((20, 700),)),
            ("lineTo", ((220, 700),)),
            ("lineTo", ((220, 0),)),
            ("closePath", ()),
        ]
        self.assertIn("self_intersection", kinds(check(recording, lsb=20)))

    def test_edge_jumping_across_a_counter_fails(self) -> None:
        # A U outline whose closing run cuts diagonally back across its counter.
        recording = [
            ("moveTo", ((100, 0),)),
            ("lineTo", ((100, 500),)),
            ("lineTo", ((200, 500),)),
            ("lineTo", ((200, 100),)),
            ("lineTo", ((300, 100),)),
            ("lineTo", ((300, 500),)),
            ("lineTo", ((400, 500),)),
            ("lineTo", ((400, 0),)),
            ("lineTo", ((350, 0),)),
            ("lineTo", ((150, 450),)),
            ("lineTo", ((150, 0),)),
            ("closePath", ()),
        ]
        found = kinds(check(recording))
        self.assertIn("self_intersection", found)
        self.assertIn("counter_crossing_jump", found)

    def test_empty_mapped_glyph_fails(self) -> None:
        self.assertEqual(kinds(check([], advance=600, lsb=0)), {"empty_outline"})


if __name__ == "__main__":
    unittest.main()

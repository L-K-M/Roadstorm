#!/usr/bin/env python3
"""Contour-validity gate for the Roadstorm Geometric UI TrueType font.

Every glyph outline is flattened (quadratic segments become short straight
edges) and checked geometrically. A glyph fails when any of these hold:

* ``self_intersection``: two edges of one contour cross, touch or overlap, an
  edge doubles back on its neighbour (a zero-width spike), an edge has zero
  length, or the contour encloses no area.
* ``counter_crossing_jump``: a straight edge crosses two or more edges of its
  own contour. Such an edge leaves the ink, jumps over a counter or the
  exterior, and re-enters, so the counter it crosses is inked or split. This is
  the defect that made ``m`` render like ``rn``.
* ``counter_crossing``: a hole (counter) contour's boundary is crossed by
  another contour, or ink from another contour lands inside a counter.
* ``orientation``: the combined winding is negative somewhere, meaning ink
  contours run counter-clockwise (the PostScript direction, not TrueType's) or
  a counter lies outside every ink contour.
* ``out_of_advance``: the outline's control box leaves ``0..advance``
  horizontally or the hhea ``descender..ascender`` band vertically, or the
  hmtx left side bearing disagrees with the outline's ``xMin`` (renderers
  position the outline by that bearing).
* ``empty_outline``: a mapped non-space character has no contours.

Separate outer contours may overlap (for example a crossbar over a stem):
TrueType renders their union under the nonzero rule. They are counted as
``allowed_outer_overlaps`` and never hide a counter, because counter integrity
is checked against the combined winding of every contour. A counter must
describe the visible counter exactly, so an ink island inside a counter is
rejected too; a design that needs one must split the counter contour.

Contour roles follow TrueType orientation: clockwise contours add ink and
counter-clockwise contours are counters. The winding analysis samples
horizontal scanlines every ``SCANLINE_STEP`` units and ignores slivers
narrower than ``MIN_INTERVAL`` units, which arise where two contours share a
boundary exactly. Defects smaller than those tolerances can escape the
sampled checks, but not the exact edge-intersection checks.
"""
from __future__ import annotations

import argparse
import hashlib
import io
import json
import sys
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

from fontTools.pens.basePen import decomposeQuadraticSegment
from fontTools.pens.recordingPen import RecordingPen
from fontTools.ttLib import TTFont

FLATTEN_STEPS = 16
SCANLINE_STEP = 2.0
MIN_INTERVAL = 1.0
ORIENTATION_EPSILON = 1e-9
MAX_EXAMPLES_PER_KIND = 4

KIND_SELF_INTERSECTION = "self_intersection"
KIND_JUMP = "counter_crossing_jump"
KIND_COUNTER = "counter_crossing"
KIND_ADVANCE = "out_of_advance"
KIND_ORIENTATION = "orientation"
KIND_EMPTY = "empty_outline"
FAILURE_KINDS = (KIND_SELF_INTERSECTION, KIND_JUMP, KIND_COUNTER, KIND_ORIENTATION, KIND_ADVANCE, KIND_EMPTY)

Point = tuple[float, float]


@dataclass(frozen=True)
class Edge:
    start: Point
    end: Point
    segment: int
    straight: bool


@dataclass
class Contour:
    edges: list[Edge]
    signed_area: float
    control_points: list[Point]

    @property
    def is_counter(self) -> bool:
        # y-up shoelace area: TrueType ink contours are clockwise (negative).
        return self.signed_area > 0.0


@dataclass
class GlyphReport:
    character: str
    glyph: str
    advance: int
    contour_count: int = 0
    allowed_outer_overlaps: int = 0
    findings: list[dict[str, Any]] = field(default_factory=list)
    _counts: dict[str, int] = field(default_factory=dict)

    def add(self, kind: str, detail: str, contour: int | None = None, at: Point | None = None) -> None:
        self._counts[kind] = self._counts.get(kind, 0) + 1
        if self._counts[kind] > MAX_EXAMPLES_PER_KIND:
            return
        finding: dict[str, Any] = {"kind": kind, "detail": detail}
        if contour is not None:
            finding["contour"] = contour
        if at is not None:
            finding["at"] = [round(at[0], 2), round(at[1], 2)]
        self.findings.append(finding)

    def as_dict(self) -> dict[str, Any]:
        return {
            "character": self.character,
            "codepoint": f"U+{ord(self.character):04X}",
            "glyph": self.glyph,
            "advance": self.advance,
            "contours": self.contour_count,
            "allowed_outer_overlaps": self.allowed_outer_overlaps,
            "finding_counts": dict(sorted(self._counts.items())),
            "findings": self.findings,
        }

    @property
    def failed(self) -> bool:
        return bool(self._counts)


def _quad_point(p0: Point, p1: Point, p2: Point, t: float) -> Point:
    u = 1.0 - t
    return (
        u * u * p0[0] + 2.0 * u * t * p1[0] + t * t * p2[0],
        u * u * p0[1] + 2.0 * u * t * p1[1] + t * t * p2[1],
    )


def _signed_area(points: list[Point]) -> float:
    return 0.5 * sum(
        points[i][0] * points[(i + 1) % len(points)][1] - points[(i + 1) % len(points)][0] * points[i][1]
        for i in range(len(points))
    )


def extract_contours(recording: list[tuple[str, tuple[Any, ...]]]) -> list[Contour]:
    """Flatten a RecordingPen trace of a TrueType glyph into closed contours."""
    contours: list[Contour] = []
    vertices: list[Point] = []
    flags: list[tuple[int, bool]] = []
    controls: list[Point] = []
    segment = 0
    current: Point | None = None

    def finish() -> None:
        nonlocal vertices, flags, controls, segment, current
        if current is None:
            return
        if vertices and vertices[-1] != vertices[0]:
            flags.append((segment, True))
            vertices.append(vertices[0])
        edges = [
            Edge(vertices[i], vertices[i + 1], flags[i][0], flags[i][1])
            for i in range(len(vertices) - 1)
        ]
        contours.append(Contour(edges, _signed_area(vertices[:-1]), controls))
        vertices, flags, controls, segment, current = [], [], [], 0, None

    for operator, arguments in recording:
        if operator == "moveTo":
            finish()
            current = (float(arguments[0][0]), float(arguments[0][1]))
            vertices = [current]
            controls = [current]
        elif operator == "lineTo":
            if current is None:
                raise ValueError("lineTo without a current point")
            current = (float(arguments[0][0]), float(arguments[0][1]))
            vertices.append(current)
            controls.append(current)
            flags.append((segment, True))
            segment += 1
        elif operator == "qCurveTo":
            if current is None or arguments[-1] is None:
                raise ValueError("contours made only of off-curve points are not supported")
            points = [(float(x), float(y)) for x, y in arguments]
            controls.extend(points)
            pieces = decomposeQuadraticSegment(points) if len(points) > 2 else [tuple(points)]
            for control, end in pieces:
                start = current
                for step in range(1, FLATTEN_STEPS + 1):
                    vertices.append(end if step == FLATTEN_STEPS else _quad_point(start, control, end, step / FLATTEN_STEPS))
                    flags.append((segment, False))
                current = end
                segment += 1
        elif operator == "closePath" or operator == "endPath":
            finish()
        else:
            raise ValueError(f"unsupported outline operator: {operator}")
    finish()
    return contours


def _orientation(a: Point, b: Point, c: Point) -> int:
    value = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
    scale = abs(b[0] - a[0]) + abs(b[1] - a[1]) + abs(c[0] - a[0]) + abs(c[1] - a[1])
    if abs(value) <= ORIENTATION_EPSILON * (scale * scale + 1.0):
        return 0
    return 1 if value > 0 else -1


def _on_segment(a: Point, b: Point, p: Point) -> bool:
    return (
        min(a[0], b[0]) - 1e-9 <= p[0] <= max(a[0], b[0]) + 1e-9
        and min(a[1], b[1]) - 1e-9 <= p[1] <= max(a[1], b[1]) + 1e-9
    )


def classify_intersection(a: Edge, b: Edge) -> tuple[str, Point] | None:
    """Return ('crossing'|'touch'|'overlap', location) or None for disjoint edges."""
    p1, p2, q1, q2 = a.start, a.end, b.start, b.end
    if (
        max(p1[0], p2[0]) < min(q1[0], q2[0]) - 1e-9
        or max(q1[0], q2[0]) < min(p1[0], p2[0]) - 1e-9
        or max(p1[1], p2[1]) < min(q1[1], q2[1]) - 1e-9
        or max(q1[1], q2[1]) < min(p1[1], p2[1]) - 1e-9
    ):
        return None
    o1 = _orientation(p1, p2, q1)
    o2 = _orientation(p1, p2, q2)
    o3 = _orientation(q1, q2, p1)
    o4 = _orientation(q1, q2, p2)
    if o1 * o2 < 0 and o3 * o4 < 0:
        denominator = (p2[0] - p1[0]) * (q2[1] - q1[1]) - (p2[1] - p1[1]) * (q2[0] - q1[0])
        t = ((q1[0] - p1[0]) * (q2[1] - q1[1]) - (q1[1] - p1[1]) * (q2[0] - q1[0])) / denominator
        return "crossing", (p1[0] + t * (p2[0] - p1[0]), p1[1] + t * (p2[1] - p1[1]))
    if o1 == o2 == o3 == o4 == 0:
        axis = 0 if abs(p2[0] - p1[0]) + abs(q2[0] - q1[0]) >= abs(p2[1] - p1[1]) + abs(q2[1] - q1[1]) else 1
        low = max(min(p1[axis], p2[axis]), min(q1[axis], q2[axis]))
        high = min(max(p1[axis], p2[axis]), max(q1[axis], q2[axis]))
        if high - low > 1e-9:
            point = p1 if min(p1[axis], p2[axis]) >= low - 1e-9 else q1
            return "overlap", point
        if high - low >= -1e-9:
            for candidate in (p1, p2):
                if _on_segment(q1, q2, candidate):
                    return "touch", candidate
            return "touch", q1
        return None
    for orientation, segment_a, segment_b, point in (
        (o1, p1, p2, q1),
        (o2, p1, p2, q2),
        (o3, q1, q2, p1),
        (o4, q1, q2, p2),
    ):
        if orientation == 0 and _on_segment(segment_a, segment_b, point):
            return "touch", point
    return None


def _check_contour(report: GlyphReport, index: int, contour: Contour) -> None:
    edges = contour.edges
    count = len(edges)
    if count < 3 or abs(contour.signed_area) < 1.0:
        report.add(KIND_SELF_INTERSECTION, "degenerate contour encloses no area", index, edges[0].start if edges else None)
        return
    jump_crossings = [0] * count
    for i, edge in enumerate(edges):
        if edge.start == edge.end:
            report.add(KIND_SELF_INTERSECTION, "zero-length edge", index, edge.start)
            continue
        following = edges[(i + 1) % count]
        dx1, dy1 = edge.end[0] - edge.start[0], edge.end[1] - edge.start[1]
        dx2, dy2 = following.end[0] - following.start[0], following.end[1] - following.start[1]
        if _orientation(edge.start, edge.end, following.end) == 0 and dx1 * dx2 + dy1 * dy2 < 0:
            report.add(KIND_SELF_INTERSECTION, "edge doubles back on its neighbour (zero-width spike)", index, edge.end)
    for i in range(count):
        for j in range(i + 2, count):
            if i == 0 and j == count - 1:
                continue
            result = classify_intersection(edges[i], edges[j])
            if result is None:
                continue
            kind, location = result
            report.add(KIND_SELF_INTERSECTION, f"edges {i} and {j} of one contour {kind}", index, location)
            if kind == "crossing":
                jump_crossings[i] += 1
                jump_crossings[j] += 1
    for i, crossings in enumerate(jump_crossings):
        if edges[i].straight and crossings >= 2:
            edge = edges[i]
            report.add(
                KIND_JUMP,
                "straight edge ({:g}, {:g}) -> ({:g}, {:g}) crosses {} edges of its own contour".format(
                    edge.start[0], edge.start[1], edge.end[0], edge.end[1], crossings
                ),
                index,
                edge.start,
            )


def _check_contour_pairs(report: GlyphReport, contours: list[Contour]) -> None:
    for a_index, a in enumerate(contours):
        for b_index in range(a_index + 1, len(contours)):
            b = contours[b_index]
            crossing: Point | None = None
            for edge_a in a.edges:
                for edge_b in b.edges:
                    result = classify_intersection(edge_a, edge_b)
                    if result is not None and result[0] == "crossing":
                        crossing = result[1]
                        break
                if crossing is not None:
                    break
            if crossing is None:
                continue
            if a.is_counter or b.is_counter:
                report.add(KIND_COUNTER, f"contours {a_index} and {b_index} cross a counter boundary", a_index, crossing)
            else:
                report.allowed_outer_overlaps += 1


def _check_winding(report: GlyphReport, contours: list[Contour]) -> None:
    edges = [(contour_index, edge) for contour_index, contour in enumerate(contours) for edge in contour.edges]
    if not edges:
        return
    low = min(min(edge.start[1], edge.end[1]) for _, edge in edges)
    high = max(max(edge.start[1], edge.end[1]) for _, edge in edges)
    counters = [index for index, contour in enumerate(contours) if contour.is_counter]
    reversed_reported = False
    inked: set[int] = set()
    y = low + SCANLINE_STEP / 2.0
    while y < high:
        crossings: list[tuple[float, int, int]] = []
        for contour_index, edge in edges:
            (x0, y0), (x1, y1) = edge.start, edge.end
            if y0 <= y < y1 or y1 <= y < y0:
                x = x0 + (y - y0) * (x1 - x0) / (y1 - y0)
                crossings.append((x, contour_index, 1 if y1 > y0 else -1))
        crossings.sort()
        per_contour = [0] * len(contours)
        total = 0
        for position, (x, contour_index, direction) in enumerate(crossings[:-1]):
            # Moving right across an upward edge leaves a counter-clockwise
            # interior; TrueType ink is clockwise, so ink = -winding.
            per_contour[contour_index] -= direction
            total -= direction
            next_x = crossings[position + 1][0]
            if next_x - x < MIN_INTERVAL:
                continue
            ink = -total
            middle = ((x + next_x) / 2.0, y)
            if ink < 0 and not reversed_reported:
                reversed_reported = True
                report.add(
                    KIND_ORIENTATION,
                    f"combined winding is {ink}: ink runs counter-clockwise or a counter lies outside all ink",
                    None,
                    middle,
                )
            for counter in counters:
                if per_contour[counter] != 0 and ink > 0 and counter not in inked:
                    inked.add(counter)
                    report.add(KIND_COUNTER, f"counter contour {counter} is inked (winding {ink})", counter, middle)
        y += SCANLINE_STEP


def validate_glyph(
    character: str,
    glyph_name: str,
    recording: list[tuple[str, tuple[Any, ...]]],
    *,
    advance: int,
    left_side_bearing: int,
    ascender: int,
    descender: int,
) -> GlyphReport:
    report = GlyphReport(character, glyph_name, advance)
    contours = extract_contours(recording)
    report.contour_count = len(contours)
    if not contours:
        if character != " ":
            report.add(KIND_EMPTY, "mapped non-space character has no contours")
        return report
    points = [point for contour in contours for point in contour.control_points]
    x_min = min(point[0] for point in points)
    x_max = max(point[0] for point in points)
    y_min = min(point[1] for point in points)
    y_max = max(point[1] for point in points)
    if x_min < 0 or x_max > advance:
        report.add(KIND_ADVANCE, f"control box x={x_min:g}..{x_max:g} leaves advance 0..{advance}")
    if y_min < descender or y_max > ascender:
        report.add(KIND_ADVANCE, f"control box y={y_min:g}..{y_max:g} leaves {descender}..{ascender}")
    if left_side_bearing != round(x_min):
        report.add(KIND_ADVANCE, f"hmtx left side bearing {left_side_bearing} differs from outline xMin {x_min:g}")
    for index, contour in enumerate(contours):
        _check_contour(report, index, contour)
    _check_contour_pairs(report, contours)
    _check_winding(report, contours)
    return report


def validate_font(font: TTFont, characters: str | None = None) -> dict[str, Any]:
    cmap = font.getBestCmap() or {}
    glyph_set = font.getGlyphSet()
    hmtx = font["hmtx"]
    ascender = int(font["hhea"].ascent)
    descender = int(font["hhea"].descent)
    selected = sorted(cmap) if characters is None else sorted({ord(character) for character in characters})
    missing = [f"U+{codepoint:04X}" for codepoint in selected if codepoint not in cmap]
    reports: list[GlyphReport] = []
    for codepoint in selected:
        if codepoint not in cmap:
            continue
        glyph_name = cmap[codepoint]
        pen = RecordingPen()
        glyph_set[glyph_name].draw(pen)
        advance, left_side_bearing = hmtx[glyph_name]
        reports.append(
            validate_glyph(
                chr(codepoint),
                glyph_name,
                pen.value,
                advance=advance,
                left_side_bearing=left_side_bearing,
                ascender=ascender,
                descender=descender,
            )
        )
    failing = [report for report in reports if report.failed]
    by_kind: dict[str, list[str]] = {kind: [] for kind in FAILURE_KINDS}
    for report in failing:
        for kind in report._counts:
            by_kind[kind].append(report.character)
    return {
        "status": "pass" if not failing and not missing else "fail",
        "glyphs_checked": len(reports),
        "contours_checked": sum(report.contour_count for report in reports),
        "missing_requested_characters": missing,
        "failing_characters": "".join(report.character for report in failing),
        "failing_by_kind": {kind: "".join(characters) for kind, characters in by_kind.items()},
        "allowed_outer_overlaps": {
            report.character: report.allowed_outer_overlaps for report in reports if report.allowed_outer_overlaps
        },
        "glyphs": [report.as_dict() for report in failing],
        "parameters": {
            "flatten_steps_per_quadratic": FLATTEN_STEPS,
            "scanline_step_units": SCANLINE_STEP,
            "min_interval_units": MIN_INTERVAL,
            "ascender": ascender,
            "descender": descender,
        },
        "limits": [
            "Geometric validity only: legibility, letter identity, spacing and hinting need visual review.",
            "Counter inking and reversed winding are sampled on scanlines; slivers under the stated tolerances can escape them.",
            "Separate ink contours may overlap; their union is what renders under the TrueType nonzero rule.",
        ],
    }


def validate_font_bytes(font_bytes: bytes, characters: str | None = None) -> dict[str, Any]:
    with TTFont(io.BytesIO(font_bytes)) as font:
        return validate_font(font, characters)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--font", type=Path, default=Path("assets/fonts/roadstorm_ui.ttf"))
    parser.add_argument("--characters", default=None, help="check only these characters (default: every cmap entry)")
    parser.add_argument("--json", action="store_true", help="print only the JSON report")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    try:
        font_bytes = args.font.read_bytes()
        report = validate_font_bytes(font_bytes, args.characters)
        report = {"font": str(args.font), "font_sha256": hashlib.sha256(font_bytes).hexdigest(), **report}
    except Exception as error:
        print(f"validate_contours: {error}", file=sys.stderr)
        return 2
    if args.json:
        print(json.dumps(report, indent=2, sort_keys=True, ensure_ascii=False))
    else:
        print(f"contours: {report['status']}")
        print(f"glyphs checked: {report['glyphs_checked']} ({report['contours_checked']} contours)")
        for kind, characters in report["failing_by_kind"].items():
            if characters:
                print(f"{kind}: {characters}")
        if report["missing_requested_characters"]:
            print("missing requested characters: " + ", ".join(report["missing_requested_characters"]))
        for glyph in report["glyphs"]:
            for finding in glyph["findings"]:
                location = f" at {finding['at']}" if "at" in finding else ""
                print(f"  {glyph['character']!r} {finding['kind']}: {finding['detail']}{location}")
    return 0 if report["status"] == "pass" else 1


if __name__ == "__main__":
    raise SystemExit(main())

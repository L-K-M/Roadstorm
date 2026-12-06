"""Shared, standard-library-only road-source layout builder for course recipes.

A course is a closed list of plan segments, each a straight or a circular arc,
with an authored width, bank and grade at its start.  The builder integrates
the segments, solves the closure freedoms, and emits a
``roadstorm.road_source.v1`` document whose knots are C1 cubic Bezier handles
in the style of ``tools/riviera_lab/generate_riviera_run.py``.

Conventions (shared with the Riviera generator):

* heading 0 travels toward -Z; the direction of travel at heading h is
  ``(sin h, grade, -cos h)``;
* a positive arc sweep turns right (clockwise seen from above), a negative
  sweep turns left; drift zones use the same sign;
* grade is dy per horizontal metre.  Each segment's grade varies linearly from
  its start grade to the next segment's start grade, so its vertical profile
  is a parabola and its anchor rise is ``0.5 * (g0 + g1) * length``;
* the final segment is a straight that returns north (heading 0) to the
  origin, so the start/finish line sits between two straights.

Closure freedoms:

* one arc may leave ``sweep=None``; it takes the remainder that makes the net
  turn exactly ``turn_total_deg`` (+360 clockwise or -360 counter-clockwise);
* one straight may leave ``length=None``; its length makes the closing x zero
  (it must not run north/south);
* the final straight's length is the remaining closing z (it must be long
  enough for the grid and is checked);
* any start grade may be the string ``"Y"``: all such knots share one grade
  value, solved so the lap closes in elevation.

The builder owns no engine access and makes no quality claim.  Godot labs
parse and measure the emitted documents.
"""

from __future__ import annotations

import json
import math
import struct
import zlib
from dataclasses import dataclass, field
from pathlib import Path

SCHEMA = "roadstorm.road_source.v1"
FREE_GRADE = "Y"


@dataclass
class Segment:
    name: str
    kind: str  # "straight" or "arc"
    width: float
    grade: float | str
    surface: str
    tags: list[str]
    length: float | None = None  # straight
    radius: float | None = None  # arc
    sweep: float | None = None  # arc, degrees, positive right
    bank: float = 0.0  # arc bank in degrees (sign follows the turn)


@dataclass
class Course:
    slug: str
    course_id: str
    revision: str
    turn_total_deg: float
    segments: list[Segment]
    min_final_straight_m: float = 120.0
    notes: dict = field(default_factory=dict)


def straight(name, length, width, grade, surface, tags):
    return Segment(name, "straight", width, grade, surface, list(tags), length=length)


def arc(name, radius, sweep, width, grade, surface, tags, bank=None):
    if bank is None:
        bank = 0.0 if sweep is None else math.copysign(min(8.0, 220.0 / radius), sweep)
    return Segment(name, "arc", width, grade, surface, list(tags), radius=radius,
                   sweep=sweep, bank=bank)


# --- Closure ---------------------------------------------------------------


def _resolved_sweeps(course: Course) -> list[float | None]:
    sweeps = []
    free = None
    total = 0.0
    for index, segment in enumerate(course.segments):
        if segment.kind != "arc":
            sweeps.append(None)
            continue
        if segment.sweep is None:
            if free is not None:
                raise ValueError("%s: more than one free sweep" % course.slug)
            free = index
            sweeps.append(None)
            continue
        sweeps.append(float(segment.sweep))
        total += float(segment.sweep)
    if free is None:
        if abs(total - course.turn_total_deg) > 1e-9:
            raise ValueError("%s: sweeps total %.6f, expected %.1f" % (course.slug, total, course.turn_total_deg))
    else:
        sweeps[free] = course.turn_total_deg - total
        if sweeps[free] == 0.0 or (course.segments[free].bank != 0.0 and
                                   math.copysign(1.0, sweeps[free]) != math.copysign(1.0, course.segments[free].bank)):
            # Default bank follows the solved turn direction.
            course.segments[free].bank = math.copysign(min(8.0, 220.0 / course.segments[free].radius), sweeps[free])
    return sweeps


def _integrate_plan(course, sweeps, lengths):
    """Return per-segment (start_x, start_z, start_heading, horizontal_length)."""
    x = z = heading = 0.0
    states = []
    for index, segment in enumerate(course.segments):
        if segment.kind == "straight":
            length = lengths[index]
            states.append((x, z, heading, length))
            x += length * math.sin(heading)
            z -= length * math.cos(heading)
        else:
            radius = float(segment.radius)
            sweep = math.radians(sweeps[index])
            length = radius * abs(sweep)
            states.append((x, z, heading, length))
            sign = 1.0 if sweep >= 0.0 else -1.0
            x += sign * radius * (math.cos(heading) - math.cos(heading + sweep))
            z += sign * radius * (math.sin(heading) - math.sin(heading + sweep))
            heading += sweep
    return states, (x, z, heading)


def solve_plan(course: Course):
    sweeps = _resolved_sweeps(course)
    final_index = len(course.segments) - 1
    final = course.segments[final_index]
    if final.kind != "straight" or final.length is not None:
        raise ValueError("%s: the final segment must be a straight with length None" % course.slug)
    free_straight = [i for i, s in enumerate(course.segments[:-1]) if s.kind == "straight" and s.length is None]
    if len(free_straight) != 1:
        raise ValueError("%s: exactly one non-final straight must have length None" % course.slug)
    solver = free_straight[0]
    lengths = [s.length if s.kind == "straight" else None for s in course.segments]
    lengths[solver] = 0.0
    lengths[final_index] = 0.0
    states, closing = _integrate_plan(course, sweeps, lengths)
    heading = states[solver][2]
    if abs(math.sin(heading)) < 0.3:
        raise ValueError("%s: x solver straight runs too close to north/south" % course.slug)
    lengths[solver] = -closing[0] / math.sin(heading)
    if lengths[solver] < 20.0:
        raise ValueError("%s: x solver straight solved to %.2f m" % (course.slug, lengths[solver]))
    states, closing = _integrate_plan(course, sweeps, lengths)
    if abs(closing[0]) > 1e-6:
        raise RuntimeError("%s: x closure residual %.3e" % (course.slug, closing[0]))
    wrapped = math.remainder(closing[2], 2.0 * math.pi)
    if abs(wrapped) > 1e-9:
        raise RuntimeError("%s: heading closure residual %.3e" % (course.slug, wrapped))
    lengths[final_index] = closing[1]
    if lengths[final_index] < course.min_final_straight_m:
        raise ValueError("%s: final straight solved to %.2f m (minimum %.1f)" %
                         (course.slug, lengths[final_index], course.min_final_straight_m))
    states, closing = _integrate_plan(course, sweeps, lengths)
    if abs(closing[0]) > 1e-6 or abs(closing[1]) > 1e-6:
        raise RuntimeError("%s: plan closure residual %s" % (course.slug, closing))
    return sweeps, lengths, states


def solve_grades(course: Course, states):
    """Return start grades with the shared free grade solved for closure."""
    count = len(course.segments)
    constant = 0.0
    coefficient = 0.0
    for index, segment in enumerate(course.segments):
        following = course.segments[(index + 1) % count]
        horizontal = states[index][3]
        for value in (segment.grade, following.grade):
            if value == FREE_GRADE:
                coefficient += 0.5 * horizontal
            else:
                constant += 0.5 * float(value) * horizontal
    if coefficient == 0.0:
        if abs(constant) > 1e-9:
            raise ValueError("%s: elevation does not close and no grade is free" % course.slug)
        free = 0.0
    else:
        free = -constant / coefficient
    return [free if s.grade == FREE_GRADE else float(s.grade) for s in course.segments], free


# --- Bezier knots ----------------------------------------------------------


def _direction(heading, grade):
    return [math.sin(heading), grade, -math.cos(heading)]


def build_document(course: Course):
    sweeps, lengths, states = solve_plan(course)
    grades, free_grade = solve_grades(course, states)
    count = len(course.segments)
    elevations = [0.0]
    for index in range(count - 1):
        horizontal = states[index][3]
        elevations.append(elevations[-1] + 0.5 * (grades[index] + grades[index + 1]) * horizontal)
    anchors = [[states[i][0], elevations[i], states[i][1]] for i in range(count)]
    headings = [states[i][2] for i in range(count)]

    def span_handles(index):
        segment = course.segments[index]
        following = (index + 1) % count
        g0, g1 = grades[index], grades[following]
        h0 = headings[index]
        h1 = headings[following] if following != 0 else 0.0
        horizontal = states[index][3]
        if segment.kind == "straight":
            reach = horizontal / 3.0
        else:
            reach = (4.0 / 3.0) * float(segment.radius) * math.tan(abs(math.radians(sweeps[index])) / 4.0)
        start, end = anchors[index], anchors[following]
        out_direction = _direction(h0, g0)
        in_direction = _direction(h1, g1)
        handle_out = [start[k] + reach * out_direction[k] for k in range(3)]
        handle_in = [end[k] - reach * in_direction[k] for k in range(3)]
        return handle_out, handle_in

    def knot_bank(index):
        previous = course.segments[(index - 1) % count]
        current = course.segments[index]
        return 0.5 * (previous.bank + current.bank)

    knots = []
    for index in range(count):
        handle_out, _ = span_handles(index)
        _, handle_in = span_handles((index - 1) % count)
        knots.append({
            "anchor": [float(v) for v in anchors[index]],
            "handle_in": [float(v) for v in handle_in],
            "handle_out": [float(v) for v in handle_out],
            "width_m": float(course.segments[index].width),
            "bank_deg": float(knot_bank(index)),
        })
    sections = []
    for index, segment in enumerate(course.segments):
        sections.append({
            "section_id": "%s.%02d_%s" % (course.slug, index + 1, segment.name),
            "surface_id": segment.surface,
            "feature_tags": list(segment.tags),
        })
    document = {
        "schema": SCHEMA,
        "course_id": course.course_id,
        "revision": course.revision,
        "closed": True,
        "knots": knots,
        "sections": sections,
    }
    plan = {
        "sweeps_deg": sweeps,
        "lengths_m": lengths,
        "horizontal_lengths_m": [s[3] for s in states],
        "grades": grades,
        "free_grade": free_grade,
        "elevations_m": elevations,
    }
    return _fixed(document), plan


def _fixed(node):
    if isinstance(node, float):
        value = round(node, 9)
        return 0.0 if value == 0.0 else value
    if isinstance(node, list):
        return [_fixed(v) for v in node]
    if isinstance(node, dict):
        return {k: _fixed(v) for k, v in node.items()}
    return node


def write_document(document, path: Path):
    path.write_text(json.dumps(document, indent=2) + "\n", encoding="utf-8")


# --- Screening -------------------------------------------------------------


def _cubic(p0, p1, p2, p3, t):
    u = 1.0 - t
    return [u ** 3 * a + 3 * u * u * t * b + 3 * u * t * t * c + t ** 3 * d
            for a, b, c, d in zip(p0, p1, p2, p3)]


def dense_samples(document, per_span=200):
    knots = document["knots"]
    points = []
    span_index = []
    for index in range(len(knots)):
        a, b = knots[index], knots[(index + 1) % len(knots)]
        control = (a["anchor"], a["handle_out"], b["handle_in"], b["anchor"])
        for step in range(per_span):
            points.append(_cubic(*control, step / per_span))
            span_index.append(index)
    stations = [0.0]
    for index in range(1, len(points) + 1):
        a, b = points[index - 1], points[index % len(points)]
        stations.append(stations[-1] + math.dist(a, b))
    return points, span_index, stations


def screen(document, min_separation_m=66.0, min_route_gap_m=160.0, max_grade=0.10):
    """Coarse layout screen: nonlocal plan separation, grade, width and bank."""
    points, span_index, stations = dense_samples(document, per_span=120)
    total = stations[-1]
    count = len(points)
    step = 2
    worst = (float("inf"), None, None)
    for i in range(0, count, step):
        xi, zi = points[i][0], points[i][2]
        for j in range(i + step, count, step):
            gap = stations[j] - stations[i]
            gap = min(gap, total - gap)
            if gap < min_route_gap_m:
                continue
            distance = math.hypot(points[j][0] - xi, points[j][2] - zi)
            if distance < worst[0]:
                worst = (distance, i, j)
    max_abs_grade = 0.0
    for i in range(count):
        a, b = points[i], points[(i + 1) % count]
        horizontal = math.hypot(b[0] - a[0], b[2] - a[2])
        if horizontal > 1e-6:
            max_abs_grade = max(max_abs_grade, abs(b[1] - a[1]) / horizontal)
    elevations = [p[1] for p in points]
    result = {
        "length_m": round(total, 3),
        "min_nonlocal_separation_m": round(worst[0], 2),
        "separation_stations_m": None if worst[1] is None else [round(stations[worst[1]], 1), round(stations[worst[2]], 1)],
        "separation_spans": None if worst[1] is None else [span_index[worst[1]], span_index[worst[2]]],
        "max_abs_grade": round(max_abs_grade, 4),
        "elevation_range_m": [round(min(elevations), 2), round(max(elevations), 2)],
        "widths_m": [min(k["width_m"] for k in document["knots"]), max(k["width_m"] for k in document["knots"])],
        "banks_deg": [min(k["bank_deg"] for k in document["knots"]), max(k["bank_deg"] for k in document["knots"])],
    }
    problems = []
    if worst[0] < min_separation_m:
        problems.append("nonlocal separation %.1f m < %.1f m" % (worst[0], min_separation_m))
    if max_abs_grade > max_grade:
        problems.append("grade %.3f > %.3f" % (max_abs_grade, max_grade))
    if result["widths_m"][0] < 9.0 or result["widths_m"][1] > 20.0:
        problems.append("width outside 9-20 m")
    if result["banks_deg"][0] < -12.0 or result["banks_deg"][1] > 12.0:
        problems.append("bank outside +/-12 degrees")
    result["problems"] = problems
    return result


# --- Plan plot (PNG, standard library) -------------------------------------


def _png(path: Path, width: int, height: int, pixels: bytearray):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    raw = b"".join(b"\x00" + bytes(pixels[y * width * 3:(y + 1) * width * 3]) for y in range(height))
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
    data += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    path.write_bytes(data)


def plot(document, path: Path, size=900):
    points, span_index, _ = dense_samples(document, per_span=200)
    xs = [p[0] for p in points]
    ys = [-p[2] for p in points]
    elevations = [p[1] for p in points]
    low, high = min(elevations), max(elevations)
    margin = 40
    scale = (size - 2 * margin) / max(max(xs) - min(xs), max(ys) - min(ys))
    width = int((max(xs) - min(xs)) * scale) + 2 * margin
    height = int((max(ys) - min(ys)) * scale) + 2 * margin
    pixels = bytearray(b"\xff" * (width * height * 3))

    def put(px, py, color, radius=1):
        for dx in range(-radius, radius + 1):
            for dy in range(-radius, radius + 1):
                x, y = px + dx, py + dy
                if 0 <= x < width and 0 <= y < height:
                    offset = (y * width + x) * 3
                    pixels[offset:offset + 3] = bytes(color)

    # 100 m grid.
    for gx in range(int(min(xs) // 100) * 100, int(max(xs)) + 100, 100):
        px = int((gx - min(xs)) * scale) + margin
        for py in range(height):
            put(px, py, (225, 225, 225), 0)
    for gy in range(int(min(ys) // 100) * 100, int(max(ys)) + 100, 100):
        py = height - (int((gy - min(ys)) * scale) + margin)
        for px in range(width):
            put(px, py, (225, 225, 225), 0)
    for index, (x, y) in enumerate(zip(xs, ys)):
        t = 0.0 if high == low else (elevations[index] - low) / (high - low)
        color = (int(40 + 200 * t), 60, int(220 - 180 * t))
        put(int((x - min(xs)) * scale) + margin, height - (int((y - min(ys)) * scale) + margin), color, 1)
    # Knots as black squares, start as green.
    for index, knot in enumerate(document["knots"]):
        x, y = knot["anchor"][0], -knot["anchor"][2]
        color = (0, 160, 0) if index == 0 else (0, 0, 0)
        put(int((x - min(xs)) * scale) + margin, height - (int((y - min(ys)) * scale) + margin), color, 3 if index == 0 else 2)
    _png(path, width, height, pixels)

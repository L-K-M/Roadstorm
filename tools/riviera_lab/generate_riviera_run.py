#!/usr/bin/env python3
"""Generate the Riviera Run graybox road source.

This is the provenance generator for ``content/courses/riviera_run.json``.
It is a small, deterministic, standard-library-only authoring tool: it lays
out a closed cubic-Bezier centreline from straight and circular-arc primitives,
solves the two closure freedoms (the north sea-view straight length and the
tunnel grade), and writes the ``roadstorm.road_source.v1`` document.

The generator owns no engine access and makes no quality claim.  The lab in
this directory parses the emitted document through the committed road
pipeline and reports what it measures.

Run from the repository root:

    python3 tools/riviera_lab/generate_riviera_run.py

The output is a plain source archive input, not a sampled or baked artifact.
"""

from __future__ import annotations

import json
import math
from pathlib import Path

SCHEMA = "roadstorm.road_source.v1"
COURSE_ID = "course.riviera_run"
REVISION = "0.1.0"

# Design constants.  The route is a closed loop with the start/finish line on
# the west coastal straight.  Horizontal distances are authored first; grade is
# dy/d(horizontal distance), so the engine's reported grade_dy_ds is slightly
# smaller than the authored value.
START_STRAIGHT_M = 350.0
ACCELERATION_STRAIGHT_M = 563.5
CLIMB_STRAIGHT_M = 500.0
CREST_STRAIGHT_M = 80.0
TUNNEL_STRAIGHT_M = 480.0

# Planned segments, in order, excluding the implicit final straight that
# returns to the start anchor.  Each entry:
#   name, kind, geometry, width_start, width_end, bank_start, bank_end,
#   grade_start, grade_end, surface, feature_tags
# width/bank/grade are continuous at every knot: a segment's end value is the
# next segment's start value.  ``None`` marks a closure-solved value.
SEGMENTS = [
    (
        "start", "straight", {"L": START_STRAIGHT_M},
        16.0, 16.0, 0.0, 0.0, 0.0, 0.0, "asphalt",
        ["start_grid", "gate_start", "beach_marina", "landmark_beach_marina",
         "scenery_beach", "scenery_marina", "racing_line", "speed_straight",
         "recovery"],
    ),
    (
        "coast_sweeper_west", "arc", {"R": 130.0, "sweep": 90.0},
        16.0, 15.0, 0.0, 6.0, 0.0, 0.0, "asphalt",
        ["broad_sweeper", "coastal", "beach_marina", "landmark_beach_marina",
         "scenery_beach", "racing_line"],
    ),
    (
        "village_approach", "straight", {"L": 120.0},
        15.0, 14.0, 6.0, 2.0, 0.0, 0.0, "asphalt",
        ["village", "scenery_village", "racing_line"],
    ),
    (
        "village_right", "arc", {"R": 60.0, "sweep": 45.0},
        14.0, 12.0, 2.0, 6.0, 0.0, 0.0, "asphalt",
        ["medium_corner", "village", "width_transition", "squeeze",
         "scenery_village"],
    ),
    (
        "village_tight_left", "arc", {"R": 35.0, "sweep": -90.0},
        12.0, 10.0, 6.0, -5.0, 0.0, 0.0, "asphalt",
        ["tight_corner", "village", "width_transition", "squeeze",
         "scenery_village"],
    ),
    (
        "village_right_exit", "arc", {"R": 55.0, "sweep": 45.0},
        10.0, 13.0, -5.0, 3.0, 0.0, 0.0, "asphalt",
        ["medium_corner", "village", "width_transition", "scenery_village"],
    ),
    (
        "acceleration_straight", "straight", {"L": ACCELERATION_STRAIGHT_M},
        13.0, 14.0, 3.0, 0.0, 0.0, 0.0, "asphalt",
        ["acceleration_straight", "aircraft_crossing",
         "landmark_aircraft_crossing", "scenery_marina", "racing_line",
         "speed_straight", "recovery"],
    ),
    (
        "cliff_sweeper_south", "arc", {"R": 110.0, "sweep": 90.0},
        14.0, 13.0, 0.0, 5.0, 0.0, 0.03, "asphalt",
        ["broad_sweeper", "cliff", "climb", "scenery_cliff", "racing_line"],
    ),
    (
        "cliff_climb", "straight", {"L": CLIMB_STRAIGHT_M},
        13.0, 12.0, 5.0, 2.0, 0.03, 0.09, "asphalt",
        ["sustained_climb", "climb", "cliff", "racing_line", "speed_climb",
         "scenery_cliff"],
    ),
    (
        "cliff_crest", "straight", {"L": CREST_STRAIGHT_M},
        12.0, 12.0, 2.0, 0.0, 0.09, -0.03, "asphalt",
        ["crest", "compression", "cliff", "scenery_cliff"],
    ),
    (
        "cliff_sweeper_north", "arc", {"R": 140.0, "sweep": 90.0},
        12.0, 12.0, 0.0, -6.0, -0.03, None, "asphalt",
        ["broad_sweeper", "crest", "downhill", "cliff", "scenery_cliff",
         "racing_line"],
    ),
    (
        "cliff_tunnel", "straight", {"L": TUNNEL_STRAIGHT_M},
        12.0, 11.0, -6.0, -2.0, None, None, "concrete",
        ["tunnel", "cliff_tunnel", "landmark_cliff_tunnel", "compression",
         "scenery_tunnel", "racing_line"],
    ),
    (
        "cliffside_left", "arc", {"R": 50.0, "sweep": -60.0},
        11.0, 11.0, -2.0, 3.0, None, -0.02, "asphalt",
        ["tight_medium_sequence", "cliffside", "sea_view", "scenery_cliff",
         "scenery_sea"],
    ),
    (
        "cliffside_tight_right", "arc", {"R": 32.0, "sweep": 120.0},
        11.0, 11.0, 3.0, -3.0, -0.02, -0.02, "asphalt",
        ["tight_corner", "tight_medium_sequence", "cliffside", "sea_view",
         "scenery_cliff", "scenery_sea"],
    ),
    (
        "cliffside_right_exit", "arc", {"R": 55.0, "sweep": -60.0},
        11.0, 13.0, -3.0, 0.0, -0.02, -0.02, "asphalt",
        ["medium_corner", "tight_medium_sequence", "cliffside", "sea_view",
         "width_transition", "scenery_cliff", "scenery_sea"],
    ),
    (
        "sea_view_straight", "straight", {"L": None},
        13.0, 14.0, 0.0, 0.0, -0.02, 0.0, "asphalt",
        ["downhill", "speed_straight", "sea_view", "scenery_sea",
         "scenery_cliff", "racing_line", "recovery"],
    ),
    (
        "return_sweeper_north", "arc", {"R": 120.0, "sweep": 90.0},
        14.0, 16.0, 0.0, 0.0, 0.0, 0.0, "asphalt",
        ["broad_sweeper", "downhill", "return", "sea_view", "scenery_sea",
         "racing_line"],
    ),
]

FINAL_SEGMENT = (
    "start_return", "straight", {"L": None},
    16.0, 16.0, 0.0, 0.0, 0.0, 0.0, "asphalt",
    ["start_grid", "gate_finish", "start_approach", "beach_marina",
     "landmark_beach_marina", "scenery_marina", "racing_line",
     "speed_straight", "recovery"],
)


def _horizontal_state(segments, sea_view_length, tunnel_grade):
    """Integrate the planned segments and return nodes plus the closing state.

    Nodes are the span start anchors.  The final planned segment's end is the
    start of the implicit final straight and is returned separately as
    ``closing``.
    """
    x = y = z = 0.0
    heading = 0.0
    nodes = []
    spans = []
    for entry in segments:
        (name, kind, geometry, width0, width1, bank0, bank1,
         grade0, grade1, _surface, _tags) = entry
        if name == "cliff_sweeper_north":
            grade1 = tunnel_grade
        elif name == "cliff_tunnel":
            grade0 = grade1 = tunnel_grade
        elif name == "cliffside_left":
            grade0 = tunnel_grade

        if kind == "straight":
            length = sea_view_length if name == "sea_view_straight" else geometry["L"]
            delta_y = 0.5 * (grade0 + grade1) * length
            x_end = x + length * math.sin(heading)
            z_end = z - length * math.cos(heading)
            y_end = y + delta_y
            horizontal_length = length
            heading_end = heading
        else:
            radius = geometry["R"]
            sweep = math.radians(geometry["sweep"])
            horizontal_length = radius * abs(sweep)
            delta_y = 0.5 * (grade0 + grade1) * horizontal_length
            # The heading is the direction of travel.  A positive sweep turns
            # right (centre on the right); a negative sweep turns left.  The
            # signed centre side is what the position integral needs.
            turn_sign = 1.0 if sweep >= 0.0 else -1.0
            x_end = x + turn_sign * radius * (
                math.cos(heading) - math.cos(heading + sweep)
            )
            z_end = z + turn_sign * radius * (
                math.sin(heading) - math.sin(heading + sweep)
            )
            y_end = y + delta_y
            heading_end = heading + sweep

        nodes.append({
            "name": name,
            "anchor": [x, y, z],
            "width_m": width0,
            "bank_deg": bank0,
            "heading": heading,
        })
        spans.append({
            "name": name,
            "kind": kind,
            "geometry": geometry,
            "width0": width0,
            "width1": width1,
            "bank0": bank0,
            "bank1": bank1,
            "grade0": grade0,
            "grade1": grade1,
            "horizontal_length": horizontal_length,
            "start": (x, y, z, heading),
            "end": (x_end, y_end, z_end, heading_end),
        })
        x, y, z, heading = x_end, y_end, z_end, heading_end
    closing = (x, y, z, heading)
    return nodes, spans, closing


def _unit_tangent(heading: float, grade: float) -> list[float]:
    """Unit 3D tangent for a horizontal heading and dy/d(horizontal) grade."""
    norm = math.sqrt(1.0 + grade * grade)
    return [math.sin(heading) / norm, grade / norm, -math.cos(heading) / norm]


def _span_control_points(span, start_anchor, end_anchor, end_heading):
    """Return handle_out/handle_in for one span, C1 with its neighbours."""
    grade0 = span["grade0"]
    grade1 = span["grade1"]
    start_heading = span["start"][3]
    if span["kind"] == "straight":
        horizontal_length = span["horizontal_length"]
        delta_y = 0.5 * (grade0 + grade1) * horizontal_length
        length_3d = math.sqrt(horizontal_length * horizontal_length + delta_y * delta_y)
        handle_length = length_3d / 3.0
        handle_out = [
            start_anchor[k] + handle_length * _unit_tangent(start_heading, grade0)[k]
            for k in range(3)
        ]
        handle_in = [
            end_anchor[k] - handle_length * _unit_tangent(end_heading, grade1)[k]
            for k in range(3)
        ]
        return handle_out, handle_in

    radius = span["geometry"]["R"]
    sweep = math.radians(span["geometry"]["sweep"])
    horizontal_handle = (4.0 / 3.0) * radius * math.tan(abs(sweep) / 4.0)
    # The direction of travel at heading h is (sin h, grade, -cos h) for both
    # turn signs; only the centre side changes with the sweep sign.
    out_direction = [math.sin(start_heading), grade0, -math.cos(start_heading)]
    in_direction = [math.sin(end_heading), grade1, -math.cos(end_heading)]
    handle_out = [
        start_anchor[k] + horizontal_handle * out_direction[k] for k in range(3)
    ]
    handle_in = [
        end_anchor[k] - horizontal_handle * in_direction[k] for k in range(3)
    ]
    return handle_out, handle_in


def build_document():
    """Solve closure and build the validated road-source dictionary."""
    sea_view_length = 150.0
    tunnel_grade = -0.045
    for _ in range(200):
        nodes, spans, closing = _horizontal_state(
            SEGMENTS, sea_view_length, tunnel_grade
        )
        error_x = closing[0]
        error_y = closing[1]
        # The sea-view straight runs west, so increasing its length reduces x.
        sea_view_length += error_x
        # The tunnel is a constant-grade straight; its grade controls the
        # residual elevation at the closing corner.
        tunnel_grade -= error_y / TUNNEL_STRAIGHT_M
        if abs(error_x) < 1.0e-9 and abs(error_y) < 1.0e-9:
            break
    else:
        raise RuntimeError("Riviera closure solve did not converge")

    nodes, spans, closing = _horizontal_state(
        SEGMENTS, sea_view_length, tunnel_grade
    )
    if abs(closing[0]) > 1.0e-7 or abs(closing[1]) > 1.0e-7:
        raise RuntimeError("Riviera closure residual is too large: %s" % (closing,))

    # The implicit final straight returns to the start anchor along -Z.
    final_start = {
        "name": FINAL_SEGMENT[0],
        "anchor": [closing[0], closing[1], closing[2]],
        "width_m": FINAL_SEGMENT[3],
        "bank_deg": FINAL_SEGMENT[5],
        "heading": closing[3],
    }
    final_length = closing[2]
    final_span = {
        "name": FINAL_SEGMENT[0],
        "kind": "straight",
        "geometry": {"L": final_length},
        "width0": FINAL_SEGMENT[3],
        "width1": FINAL_SEGMENT[4],
        "bank0": FINAL_SEGMENT[5],
        "bank1": FINAL_SEGMENT[6],
        "grade0": 0.0,
        "grade1": 0.0,
        "horizontal_length": final_length,
        "start": (closing[0], closing[1], closing[2], closing[3]),
        "end": (0.0, 0.0, 0.0, 0.0),
    }
    all_spans = spans + [final_span]
    all_nodes = nodes + [final_start]

    # Knot i is the start of span i; the closing knot is span N-1's end and is
    # represented by knot 0.  Handle_in of knot i comes from span i-1's end;
    # handle_out comes from span i's start.
    knot_count = len(all_spans)
    knots = []
    for index in range(knot_count):
        node = all_nodes[index]
        next_node = all_nodes[(index + 1) % knot_count]
        span = all_spans[index]
        previous_span = all_spans[(index - 1) % knot_count]
        handle_out, _ = _span_control_points(
            span, node["anchor"], next_node["anchor"], next_node["heading"]
        )
        _, handle_in = _span_control_points(
            previous_span,
            all_nodes[(index - 1) % knot_count]["anchor"],
            node["anchor"],
            node["heading"],
        )
        knots.append({
            "anchor": [float(v) for v in node["anchor"]],
            "handle_in": [float(v) for v in handle_in],
            "handle_out": [float(v) for v in handle_out],
            "width_m": float(node["width_m"]),
            "bank_deg": float(node["bank_deg"]),
        })

    sections = []
    for index, entry in enumerate(SEGMENTS + [FINAL_SEGMENT]):
        name, _kind, _geometry, _w0, _w1, _b0, _b1, _g0, _g1, surface, tags = entry
        sections.append({
            "section_id": "riviera.%02d_%s" % (index + 1, name),
            "surface_id": surface,
            "feature_tags": list(tags),
        })

    return {
        "schema": SCHEMA,
        "course_id": COURSE_ID,
        "revision": REVISION,
        "closed": True,
        "knots": knots,
        "sections": sections,
    }


def _round(value: float) -> float:
    return round(value, 9)


def main() -> None:
    document = build_document()
    # Stable, readable serialization: 9 decimal places is far below the
    # transport closure tolerance and keeps the authored values auditable.
    text = json.dumps(document, indent=2)
    # json.dumps writes full float repr; re-encode the numeric leaves with a
    # fixed precision so the file is stable across Python versions.
    def fix(node):
        if isinstance(node, float):
            return _round(node)
        if isinstance(node, list):
            return [fix(v) for v in node]
        if isinstance(node, dict):
            return {k: fix(v) for k, v in node.items()}
        return node

    fixed = fix(document)
    output = Path(__file__).resolve().parents[2] / "content" / "courses" / "riviera_run.json"
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(fixed, indent=2) + "\n", encoding="utf-8")
    print("wrote %s (%d knots, %d sections)" % (output, len(fixed["knots"]), len(fixed["sections"])))


if __name__ == "__main__":
    main()

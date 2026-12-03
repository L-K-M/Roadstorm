#!/usr/bin/env python3
"""Deterministically author the Emerald Rally and Metro Sunset recipes.

The anchors are original asymmetric loops. Each is uniformly scaled to its
length target after cubic arc-length integration. Handle lengths vary by knot
to create deliberate rhythm without inventing sampled geometry in the source.
Only the Python standard library is used; no central manifests are touched.
"""
import hashlib
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPACING = 0.5

EMERALD = [
    ((0, 0, 0), 16.0, 0.0),
    ((0, 0, -260), 16.0, 0.0),
    ((80, 1, -460), 15.0, 3.0),
    ((240, 2, -540), 14.0, 5.0),
    ((430, 4, -500), 13.0, 2.0),
    ((560, 7, -380), 12.0, -4.0),
    ((650, 12, -220), 11.0, -3.0),
    ((590, 9, -40), 11.0, 2.0),
    ((470, 3, 80), 12.0, 5.0),
    ((310, 0, 180), 13.0, 1.0),
    ((140, 0, 260), 15.0, 0.0),
    ((-30, 1, 300), 16.0, -2.0),
    ((-180, 2, 230), 14.0, -5.0),
    ((-230, 1, 70), 13.0, -2.0),
    ((-140, 0, -10), 16.0, 0.0),
]

METRO = [
    ((0, 15, 0), 20.0, 0.0),
    ((0, 15, -550), 20.0, 0.0),
    ((80, 15, -850), 19.0, 2.0),
    ((310, 16, -950), 18.0, 4.0),
    ((620, 12, -820), 18.0, 1.0),
    ((760, 8, -620), 16.0, -4.0),
    ((700, 6, -480), 12.0, -5.0),
    ((810, 5, -340), 11.0, -6.0),
    ((730, 4, -160), 11.0, 2.0),
    ((580, 5, -80), 12.0, 5.0),
    ((420, 8, -20), 13.0, 3.0),
    ((300, 15, 120), 14.0, -2.0),
    ((80, 20, 250), 15.0, -3.0),
    ((-180, 19, 230), 16.0, 0.0),
    ((-360, 18, 80), 16.0, 1.0),
    ((-360, 17, 0), 17.0, 3.0),
    ((-280, 16, -60), 18.0, 0.0),
    ((-140, 15, 120), 19.0, 0.0),
    ((0, 15, 60), 20.0, 0.0),
]

EMERALD_SECTIONS = [
    ("01_start_grid", "asphalt", ["start_grid", "gate_start", "speed_straight", "recovery", "exclude_scenery_from_grid", "forest"]),
    ("02_forest_entry", "asphalt", ["broad_sweeper", "forest", "scenery_forest", "exclude_scenery_from_road"]),
    ("03_forest_right", "asphalt", ["medium_corner", "forest", "scenery_forest", "exclude_scenery_from_road"]),
    ("04_gravel_entry", "gravel", ["gravel", "width_transition", "surface_warning", "forest", "scenery_gravel", "exclude_scenery_from_road"]),
    ("05_gravel_exit", "gravel", ["gravel", "surface_warning", "width_transition", "forest", "scenery_gravel", "exclude_scenery_from_road"]),
    ("06_lake_climb", "asphalt", ["sustained_climb", "lake_view", "broad_sweeper", "scenery_lake", "exclude_scenery_from_road"]),
    ("07_lake_crest", "asphalt", ["crest", "compression", "lake_view", "scenery_lake", "exclude_scenery_from_road"]),
    ("08_lake_compression", "asphalt", ["compression", "medium_corner", "width_transition", "lake_view", "scenery_lake", "exclude_scenery_from_road"]),
    ("09_cascade_approach", "asphalt", ["broad_sweeper", "downhill", "cascade_view", "landmark_cascade", "scenery_cascade", "exclude_scenery_from_road"]),
    ("10_timber_bridge_entry", "asphalt", ["bridge", "timber_bridge", "landmark_timber_bridge", "scenery_lake", "exclude_scenery_from_bridge_corridor"]),
    ("11_timber_bridge", "asphalt", ["bridge", "timber_bridge", "landmark_timber_bridge", "scenery_lake", "exclude_scenery_from_bridge_corridor"]),
    ("12_bridge_exit", "asphalt", ["bridge", "timber_bridge", "downhill", "scenery_lake", "exclude_scenery_from_bridge_corridor"]),
    ("13_cascade_bend", "asphalt", ["tight_medium_sequence", "cascade_view", "landmark_cascade", "scenery_cascade", "exclude_scenery_from_road"]),
    ("14_forest_return", "asphalt", ["tight_medium_sequence", "forest", "scenery_forest", "exclude_scenery_from_road"]),
    ("15_start_return", "asphalt", ["start_grid", "gate_finish", "start_approach", "speed_straight", "recovery", "exclude_scenery_from_grid", "forest"]),
]

METRO_SECTIONS = [
    ("01_elevated_start", "concrete", ["start_grid", "gate_start", "elevated_expressway", "speed_straight", "recovery", "exclude_scenery_from_grid", "skyline_view", "landmark_skyline"]),
    ("02_expressway", "concrete", ["elevated_expressway", "speed_straight", "acceleration_straight", "skyline_view", "exclude_scenery_from_road"]),
    ("03_skyline_sweep", "concrete", ["broad_sweeper", "elevated_expressway", "skyline_view", "landmark_skyline", "exclude_scenery_from_road"]),
    ("04_crane_sweep", "concrete", ["broad_sweeper", "elevated_expressway", "crane_view", "landmark_cranes", "exclude_scenery_from_road"]),
    ("05_ship_approach", "concrete", ["broad_sweeper", "downhill", "ship_view", "landmark_ship", "exclude_scenery_from_road"]),
    ("06_docks_entry", "concrete", ["tight_medium_sequence", "width_transition", "docks", "scenery_containers", "exclude_scenery_from_road"]),
    ("07_docks_right", "asphalt", ["tight_corner", "tight_medium_sequence", "docks", "scenery_containers", "exclude_scenery_from_road"]),
    ("08_docks_left", "asphalt", ["medium_corner", "tight_medium_sequence", "docks", "width_transition", "scenery_containers", "exclude_scenery_from_road"]),
    ("09_docks_exit", "concrete", ["medium_corner", "docks", "crane_view", "landmark_cranes", "exclude_scenery_from_road"]),
    ("10_interchange_climb", "concrete", ["sustained_climb", "interchange", "exclude_scenery_from_road"]),
    ("11_interchange_sweep", "concrete", ["long_interchange_sweep", "broad_sweeper", "interchange", "crest", "compression", "exclude_scenery_from_road"]),
    ("12_bridge_approach", "concrete", ["bridge", "suspension_bridge", "landmark_suspension_bridge", "exclude_scenery_from_bridge_corridor"]),
    ("13_suspension_bridge", "concrete", ["bridge", "suspension_bridge", "landmark_suspension_bridge", "skyline_view", "exclude_scenery_from_bridge_corridor"]),
    ("14_bridge_return", "concrete", ["bridge", "suspension_bridge", "broad_sweeper", "exclude_scenery_from_bridge_corridor"]),
    ("15_harbor_sweeper", "concrete", ["broad_sweeper", "ship_view", "landmark_ship", "exclude_scenery_from_road"]),
    ("16_crane_return", "concrete", ["medium_corner", "crane_view", "landmark_cranes", "exclude_scenery_from_road"]),
    ("17_skyline_return", "concrete", ["speed_straight", "elevated_expressway", "skyline_view", "exclude_scenery_from_road"]),
    ("18_start_approach", "concrete", ["start_approach", "elevated_expressway", "recovery", "exclude_scenery_from_grid", "skyline_view"]),
    ("19_finish_return", "concrete", ["start_grid", "gate_finish", "elevated_expressway", "speed_straight", "recovery", "exclude_scenery_from_grid", "skyline_view", "landmark_skyline"]),
]


def add(a, b):
    return tuple(x + y for x, y in zip(a, b))


def sub(a, b):
    return tuple(x - y for x, y in zip(a, b))


def mul(a, k):
    return tuple(x * k for x in a)


def dot(a, b):
    return sum(x * y for x, y in zip(a, b))


def cubic(p0, p1, p2, p3, t):
    u = 1.0 - t
    return tuple(u ** 3 * a + 3 * u * u * t * b + 3 * u * t * t * c + t ** 3 * d
                 for a, b, c, d in zip(p0, p1, p2, p3))


def derivative(p0, p1, p2, p3, t):
    u = 1.0 - t
    return tuple(3 * u * u * (b - a) + 6 * u * t * (c - b) + 3 * t * t * (d - c)
                 for a, b, c, d in zip(p0, p1, p2, p3))


def make_handles(anchors):
    handles = []
    count = len(anchors)
    for i in range(count):
        previous = anchors[(i - 1) % count]
        current = anchors[i]
        following = anchors[(i + 1) % count]
        # Varied but symmetric tangent magnitudes keep seam continuity while
        # changing the rhythm from span to span.
        tension = (0.19, 0.22, 0.17, 0.24, 0.20)[i % 5]
        if count == 19 and i in (14, 15):
            # The harbor return needs shorter handles to avoid an S-curve
            # below the 28 m design radius while retaining seam clearance.
            tension = 0.12
        if count == 19 and i in (0, count - 1):
            # The long expressway meets a short return chord at the seam.
            # Shorter seam handles avoid overshoot while retaining C1 tangent
            # direction and a broad approach.
            tension = 0.10
        handle_in = sub(current, mul(sub(following, previous), tension))
        handle_out = add(current, mul(sub(following, previous), tension))
        if count == 19 and i == count - 1:
            chord = sub(following, current)
            chord_length = math.sqrt(dot(chord, chord))
            direction = mul(chord, 1.0 / chord_length)
            handle_out = add(current, mul(direction, 21.0))
            # The previous span approaches this knot from the opposite side
            # of the following anchor. Its incoming handle must stay behind
            # the knot along the outgoing chord; the generic predecessor /
            # successor difference points forward and creates a cusp that the
            # shared strip baker correctly refuses.
            handle_in = sub(current, mul(direction, 44.0))
        handles.append((handle_in, handle_out))
    return handles


def curve_length(anchors, handles):
    total = 0.0
    for i in range(len(anchors)):
        j = (i + 1) % len(anchors)
        points = (anchors[i], handles[i][1], handles[j][0], anchors[j])
        previous = points[0]
        for step in range(1, 201):
            t = step / 200.0
            point = cubic(*points, t)
            total += math.sqrt(dot(sub(point, previous), sub(point, previous)))
            previous = point
    return total


def generate(course_id, target, authored, sections):
    anchors = [tuple(float(v) for v in row[0]) for row in authored]
    widths = [row[1] for row in authored]
    banks = [row[2] for row in authored]
    handles = make_handles(anchors)
    raw_length = curve_length(anchors, handles)
    scale = target / raw_length
    anchors = [mul(point, scale) for point in anchors]
    handles = [tuple(mul(point, scale) for point in pair) for pair in handles]
    knots = []
    for i, anchor in enumerate(anchors):
        knots.append({
            "anchor": [round(v, 9) for v in anchor],
            "handle_in": [round(v, 9) for v in handles[i][0]],
            "handle_out": [round(v, 9) for v in handles[i][1]],
            "width_m": widths[i], "bank_deg": banks[i],
        })
    document = {
        "schema": "roadstorm.road_source.v1", "course_id": "course." + course_id,
        "revision": "0.1.0", "closed": True, "knots": knots,
        "sections": [{"section_id": course_id + "." + sid, "surface_id": surface,
                      "feature_tags": tags} for sid, surface, tags in sections],
    }
    return document, raw_length * scale


def main():
    records = []
    for course_id, target, authored, sections in [
        ("emerald_rally", 3500.0, EMERALD, EMERALD_SECTIONS),
        ("metro_sunset", 3800.0, METRO, METRO_SECTIONS),
    ]:
        document, length = generate(course_id, target, authored, sections)
        path = ROOT / "content/courses" / (course_id + ".json")
        path.write_text(json.dumps(document, indent=2) + "\n")
        records.append({"course": course_id, "target_m": target,
                        "integrated_length_m": round(length, 6), "knot_count": len(authored)})
    print(json.dumps({"sources": records}, sort_keys=True))


if __name__ == "__main__":
    main()

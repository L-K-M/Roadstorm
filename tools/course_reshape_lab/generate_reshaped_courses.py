#!/usr/bin/env python3
"""Generate the reshaped Alpine, Canyon, Stormpeak, Emerald and Metro road sources.

Provenance generator for J33/J34 (2026-12-06).  Each course is an original
closed circuit authored from straight and circular-arc primitives with
``course_layout.py``.  All three mountain courses run clockwise so their
left-side backdrop landmarks stay outside the loop, but each has a different
plan, length, corner mix and elevation profile:

* Alpine Switchback: start valley, waterfall climb into an alternating
  hairpin stack, narrow crest traverse, long downhill esses, viaduct descent.
* Canyon Voltage: fast open straights, a narrowing rock cut into cambered
  gorge turns, a rail crossing, a rolling ridge and a red-rock chicane.
* Stormpeak Finale: dam climb, technical summit sequence, mountain tunnel,
  storm-light descent, turbine esses and a double-apex final complex.
  The hardest course keeps wide corner exits for recovery.
* Emerald Rally: flowing forest bends with the start grid on a straight.
* Metro Sunset (2026-12-06, after J33/J34): elevated expressway into two
  broad skyline/crane sweepers, a descending ship approach, tighter docks
  esses, the interchange climb and cresting sweep, the suspension bridge and
  a right-left-right-left return to the grid. It keeps its 0.1.0 section IDs.

Run from the repository root:

    python3 tools/course_reshape_lab/generate_reshaped_courses.py [--check] [--plot-dir DIR]

``--check`` regenerates in memory and fails if a committed file differs.
The generator owns no engine access; Godot labs measure the emitted files.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from course_layout import Course, FREE_GRADE as Y, arc, build_document, plot, screen, straight  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
REVISION = "0.2.0"

START_TAGS = ["start_grid", "gate_start", "racing_line", "speed_straight", "recovery",
              "exclude_scenery_from_road", "exclude_scenery_from_grid"]
FINISH_TAGS = ["start_grid", "gate_finish", "start_approach", "racing_line", "speed_straight",
               "recovery", "exclude_scenery_from_grid"]


ALPINE = Course(
    slug="alpine_switchback",
    course_id="course.alpine_switchback",
    revision=REVISION,
    turn_total_deg=360.0,
    segments=[
        straight("start_grid", 240.0, 16.0, 0.0, "asphalt", START_TAGS + ["scenery_pine"]),
        arc("meadow_left", 150.0, -40.0, 16.0, 0.0, "asphalt",
            ["broad_sweeper", "racing_line", "width_transition", "scenery_pine"]),
        straight("waterfall_climb", 260.0, 14.0, 0.03, "asphalt",
                 ["sustained_climb", "climb", "waterfall", "speed_straight", "scenery_cliff",
                  "exclude_landmark_from_turn_sightline"]),
        arc("switchback_hairpin_right", 36.0, 90.0, 12.0, 0.05, "asphalt",
            ["tight_corner", "tight_medium_sequence", "sustained_climb", "climb", "squeeze",
             "exclude_scenery_from_road"], bank=6.0),
        arc("switchback_hairpin_right_exit", 36.0, 90.0, 12.0, 0.05, "asphalt",
            ["tight_medium_sequence", "sustained_climb", "climb", "squeeze", "exclude_scenery_from_road"],
            bank=6.0),
        straight("switchback_leg", 150.0, 12.0, 0.05, "asphalt",
                 ["tight_medium_sequence", "sustained_climb", "climb", "speed_straight", "squeeze",
                  "scenery_pine"]),
        arc("switchback_hairpin_left", 36.0, -90.0, 12.0, 0.05, "asphalt",
            ["tight_corner", "tight_medium_sequence", "sustained_climb", "climb", "squeeze",
             "exclude_scenery_from_road"], bank=-6.0),
        arc("switchback_hairpin_left_exit", 36.0, -90.0, 12.0, 0.05, "asphalt",
            ["tight_medium_sequence", "sustained_climb", "climb", "squeeze", "recovery",
             "exclude_scenery_from_road"], bank=-6.0),
        straight("switchback_exit", 120.0, 12.0, 0.05, "asphalt",
                 ["climb", "width_transition", "squeeze", "speed_straight", "scenery_pine"]),
        arc("ridge_sweeper", 150.0, 130.0, 10.0, 0.03, "asphalt",
            ["broad_sweeper", "climb", "squeeze", "racing_line", "scenery_peak"]),
        straight("narrow_traverse", 200.0, 10.0, 0.02, "concrete",
                 ["climb", "squeeze", "speed_straight", "cable_car_crossing", "scenery_peak"]),
        straight("traverse_crest", 120.0, 10.0, 0.02, "concrete",
                 ["crest", "squeeze", "speed_straight", "scenery_peak"]),
        arc("summit_sweeper", 130.0, 90.0, 10.0, -0.05, "asphalt",
            ["broad_sweeper", "downhill", "width_transition", "racing_line", "scenery_peak"]),
        arc("esses_left", 70.0, -60.0, 14.0, -0.06, "asphalt",
            ["medium_corner", "tight_medium_sequence", "sustained_descent", "downhill", "width_transition",
             "scenery_pine"]),
        straight("esses_link", 50.0, 12.0, -0.06, "asphalt",
                 ["tight_medium_sequence", "sustained_descent", "downhill", "squeeze", "scenery_pine"]),
        arc("esses_right", 55.0, 110.0, 12.0, -0.06, "asphalt",
            ["medium_corner", "tight_medium_sequence", "sustained_descent", "downhill", "squeeze",
             "recovery", "scenery_pine"]),
        straight("esses_link_lower", 40.0, 12.0, -0.06, "asphalt",
                 ["tight_medium_sequence", "sustained_descent", "downhill", "squeeze", "scenery_pine"]),
        arc("esses_left_exit", 75.0, -70.0, 12.0, -0.06, "asphalt",
            ["medium_corner", "tight_medium_sequence", "sustained_descent", "downhill", "width_transition",
             "scenery_pine"]),
        straight("viaduct_descent", 520.0, 14.0, -0.06, "concrete",
                 ["acceleration_straight", "sustained_descent", "downhill", "speed_straight", "bridge",
                  "scenery_peak", "racing_line", "recovery", "exclude_scenery_from_bridge_corridor"]),
        arc("valley_sweeper", 160.0, None, 14.0, Y, "asphalt",
            ["broad_sweeper", "racing_line", "scenery_lake"]),
        straight("lake_straight", None, 15.0, 0.0, "asphalt",
                 ["speed_straight", "lake_view", "scenery_lake", "racing_line", "recovery"]),
        arc("lake_return", 120.0, 90.0, 16.0, 0.0, "asphalt",
            ["broad_sweeper", "lake_view", "scenery_lake", "racing_line"]),
        straight("finish_return", None, 16.0, 0.0, "asphalt", FINISH_TAGS + ["scenery_pine"]),
    ],
)

CANYON = Course(
    slug="canyon_voltage",
    course_id="course.canyon_voltage",
    revision=REVISION,
    turn_total_deg=360.0,
    segments=[
        straight("start_grid", 220.0, 16.0, 0.0, "asphalt", START_TAGS + ["scenery_canyon"]),
        arc("wind_farm_sweeper", 250.0, 80.0, 16.0, 0.0, "asphalt",
            ["broad_sweeper", "wind_farm", "racing_line", "scenery_canyon",
             "exclude_landmark_from_turn_sightline"]),
        straight("voltage_straight", 400.0, 15.0, -0.01, "asphalt",
                 ["acceleration_straight", "speed_straight", "downhill", "racing_line", "recovery",
                  "scenery_canyon"]),
        straight("rock_cut_entry", 110.0, 15.0, 0.0, "asphalt",
                 ["rock_cut", "width_transition", "speed_straight", "scenery_cliff", "exclude_scenery_from_road"]),
        arc("gorge_left", 65.0, -60.0, 11.0, 0.01, "asphalt",
            ["medium_corner", "tight_medium_sequence", "squeeze", "climb", "scenery_cliff"], bank=-9.0),
        arc("gorge_right", 50.0, 55.0, 11.0, 0.025, "asphalt",
            ["medium_corner", "tight_medium_sequence", "squeeze", "climb", "scenery_cliff"], bank=10.0),
        arc("gorge_right_exit", 50.0, 55.0, 11.0, 0.025, "asphalt",
            ["tight_medium_sequence", "squeeze", "scenery_cliff", "recovery"], bank=10.0),
        arc("gorge_left_exit", 80.0, -35.0, 11.0, 0.01, "asphalt",
            ["medium_corner", "tight_medium_sequence", "width_transition", "squeeze", "scenery_canyon"],
            bank=-7.0),
        straight("rail_crossing", 180.0, 13.0, 0.0, "asphalt",
                 ["freight_train_crossing", "speed_straight", "racing_line", "recovery", "scenery_canyon",
                  "exclude_scenery_from_road"]),
        arc("mesa_sweeper", 220.0, 85.0, 14.0, 0.0, "asphalt",
            ["broad_sweeper", "climb", "racing_line", "scenery_canyon"]),
        straight("ridge_climb", 300.0, 14.0, 0.04, "asphalt",
                 ["sustained_climb", "climb", "speed_straight", "rolling_ridge", "scenery_canyon"]),
        straight("rolling_ridge_crest", 180.0, 14.0, 0.06, "asphalt",
                 ["crest", "rolling_ridge", "speed_straight", "scenery_canyon"]),
        straight("rolling_ridge_dip", 100.0, 14.0, -0.05, "asphalt",
                 ["compression", "rolling_ridge", "downhill", "speed_straight", "scenery_canyon"]),
        arc("overlook_sweeper", 240.0, 90.0, 15.0, 0.02, "asphalt",
            ["broad_sweeper", "canyon_overlook", "racing_line", "scenery_canyon",
             "exclude_landmark_from_turn_sightline"]),
        straight("red_rock_approach", 70.0, 14.0, 0.0, "asphalt",
                 ["width_transition", "squeeze", "scenery_cliff"]),
        arc("red_rock_right", 55.0, 45.0, 12.0, 0.0, "asphalt",
            ["medium_corner", "tight_medium_sequence", "squeeze", "scenery_cliff"]),
        arc("red_rock_left", 40.0, -90.0, 11.0, 0.0, "asphalt",
            ["tight_corner", "tight_medium_sequence", "squeeze", "scenery_cliff",
             "exclude_scenery_from_road"]),
        arc("red_rock_right_exit", 60.0, 45.0, 12.0, 0.0, "asphalt",
            ["medium_corner", "tight_medium_sequence", "width_transition", "squeeze", "recovery",
             "scenery_cliff"]),
        straight("canyon_floor", None, 15.0, Y, "asphalt",
                 ["sustained_descent", "downhill", "speed_straight", "racing_line", "recovery",
                  "scenery_canyon"]),
        arc("wash_right", 220.0, 50.0, 15.0, Y, "asphalt",
            ["broad_sweeper", "downhill", "racing_line", "scenery_canyon"]),
        arc("wash_left", 220.0, -50.0, 15.0, Y, "asphalt",
            ["broad_sweeper", "downhill", "racing_line", "scenery_canyon"]),
        arc("return_sweeper", 140.0, None, 15.0, -0.01, "asphalt",
            ["broad_sweeper", "racing_line", "scenery_canyon"]),
        straight("finish_return", None, 16.0, 0.0, "asphalt", FINISH_TAGS + ["scenery_canyon"]),
    ],
)

STORMPEAK = Course(
    slug="stormpeak_finale",
    course_id="course.stormpeak_finale",
    revision=REVISION,
    turn_total_deg=360.0,
    segments=[
        straight("start_grid", 240.0, 16.0, 0.0, "asphalt", START_TAGS + ["scenery_peak"]),
        arc("dam_approach", 180.0, 40.0, 16.0, 0.0, "asphalt",
            ["broad_sweeper", "dam", "racing_line", "width_transition", "scenery_cliff",
             "exclude_landmark_from_turn_sightline"]),
        straight("dam_climb", 420.0, 14.0, 0.03, "asphalt",
                 ["sustained_climb", "climb", "dam_spillway", "speed_straight", "racing_line",
                  "exclude_scenery_from_road"]),
        straight("dam_crest", 110.0, 14.0, 0.075, "asphalt",
                 ["crest", "climb", "speed_straight", "scenery_peak"]),
        arc("summit_left", 45.0, -60.0, 13.0, 0.0, "asphalt",
            ["tight_corner", "tight_medium_sequence", "width_transition", "scenery_peak"]),
        arc("summit_hairpin", 38.0, 75.0, 11.0, 0.0, "asphalt",
            ["tight_corner", "tight_medium_sequence", "squeeze", "exclude_scenery_from_road"], bank=6.0),
        arc("summit_hairpin_exit", 38.0, 75.0, 11.0, 0.0, "asphalt",
            ["tight_medium_sequence", "width_transition", "squeeze", "exclude_scenery_from_road"], bank=6.0),
        straight("summit_link", 60.0, 14.0, 0.0, "asphalt",
                 ["tight_medium_sequence", "recovery", "scenery_peak"]),
        arc("summit_left_exit", 55.0, -40.0, 14.0, 0.0, "asphalt",
            ["medium_corner", "tight_medium_sequence", "recovery", "scenery_peak"]),
        arc("tunnel_approach", 160.0, 50.0, 14.0, 0.0, "asphalt",
            ["broad_sweeper", "racing_line", "scenery_peak"]),
        straight("mountain_tunnel", 460.0, 13.0, -0.01, "concrete",
                 ["tunnel", "mountain_tunnel", "acceleration_straight", "downhill", "speed_straight", "racing_line",
                  "exclude_scenery_from_tunnel_portal"]),
        straight("storm_light_burst", 180.0, 14.0, -0.015, "asphalt",
                 ["storm_light", "downhill", "speed_straight", "racing_line", "recovery", "scenery_peak"]),
        arc("storm_right", 75.0, 50.0, 14.0, -0.02, "asphalt",
            ["medium_corner", "tight_medium_sequence", "downhill", "scenery_peak"]),
        arc("storm_left", 70.0, -50.0, 13.0, -0.02, "asphalt",
            ["medium_corner", "tight_medium_sequence", "downhill", "recovery", "scenery_peak"]),
        arc("storm_sweeper", 160.0, 90.0, 14.0, -0.025, "asphalt",
            ["broad_sweeper", "storm_light", "downhill", "racing_line",
             "exclude_landmark_from_turn_sightline"]),
        straight("ridge_descent", 260.0, 14.0, -0.035, "asphalt",
                 ["turbine_ridge", "downhill", "speed_straight", "racing_line", "scenery_peak"]),
        arc("turbine_esses_left", 50.0, -50.0, 13.0, -0.03, "asphalt",
            ["medium_corner", "tight_medium_sequence", "downhill", "scenery_peak"]),
        arc("turbine_esses_right", 45.0, 100.0, 12.0, -0.03, "asphalt",
            ["tight_corner", "tight_medium_sequence", "downhill", "squeeze", "exclude_scenery_from_road"]),
        arc("turbine_esses_left_exit", 55.0, -50.0, 14.0, -0.03, "asphalt",
            ["medium_corner", "tight_medium_sequence", "downhill", "recovery", "scenery_peak"]),
        straight("ridge_compression", 70.0, 15.0, -0.04, "asphalt",
                 ["compression", "downhill", "recovery", "scenery_peak"]),
        arc("basin_sweeper", 200.0, 40.0, 15.0, 0.01, "asphalt",
            ["broad_sweeper", "racing_line", "scenery_peak"]),
        straight("summit_view_straight", None, 15.0, Y, "asphalt",
                 ["speed_straight", "summit_view", "racing_line", "recovery", "scenery_peak"]),
        arc("final_chicane_left", 60.0, -45.0, 14.0, Y, "asphalt",
            ["medium_corner", "tight_medium_sequence", "summit_view", "scenery_peak"]),
        arc("final_chicane_right", 60.0, 45.0, 14.0, 0.0, "asphalt",
            ["medium_corner", "tight_medium_sequence", "summit_view", "recovery", "scenery_peak"]),
        straight("final_climb", 120.0, 15.0, 0.0, "asphalt",
                 ["speed_straight", "summit_view", "racing_line", "recovery", "scenery_peak"]),
        arc("summit_return", 120.0, None, 15.0, 0.0, "asphalt",
            ["broad_sweeper", "summit_view", "racing_line", "scenery_peak"]),
        straight("finish_return", None, 16.0, 0.0, "asphalt", FINISH_TAGS + ["summit_view", "scenery_peak"]),
    ],
)

EMERALD = Course(
    slug="emerald_rally",
    course_id="course.emerald_rally",
    revision=REVISION,
    turn_total_deg=360.0,
    segments=[
        straight("start_grid", 440.0, 16.0, 0.0, "asphalt",
                 START_TAGS + ["acceleration_straight", "forest"]),
        arc("forest_entry", 260.0, 90.0, 16.0, 0.0, "asphalt",
            ["broad_sweeper", "forest", "scenery_forest", "racing_line", "exclude_scenery_from_road"]),
        arc("forest_right", 85.0, 55.0, 15.0, 0.0, "asphalt",
            ["medium_corner", "tight_medium_sequence", "forest", "scenery_forest", "exclude_scenery_from_road"]),
        arc("gravel_entry", 90.0, -65.0, 15.0, 0.01, "gravel",
            ["gravel", "medium_corner", "tight_medium_sequence", "width_transition", "surface_warning", "forest",
             "scenery_gravel", "exclude_scenery_from_road"]),
        arc("gravel_exit", 85.0, 55.0, 12.0, 0.02, "gravel",
            ["gravel", "medium_corner", "tight_medium_sequence", "surface_warning", "width_transition", "forest",
             "scenery_gravel", "exclude_scenery_from_road"]),
        straight("lake_climb", 440.0, 14.0, 0.03, "asphalt",
                 ["sustained_climb", "climb", "lake_view", "speed_straight", "scenery_lake",
                  "exclude_scenery_from_road"]),
        straight("lake_crest", 140.0, 13.0, 0.05, "asphalt",
                 ["crest", "lake_view", "speed_straight", "scenery_lake", "exclude_scenery_from_road"]),
        straight("lake_compression", 110.0, 13.0, -0.05, "asphalt",
                 ["compression", "downhill", "lake_view", "speed_straight", "scenery_lake",
                  "exclude_scenery_from_road"]),
        arc("lake_sweeper", 260.0, 85.0, 13.0, 0.02, "asphalt",
            ["broad_sweeper", "width_transition", "lake_view", "racing_line", "scenery_lake",
             "exclude_scenery_from_road"]),
        arc("cascade_approach", 300.0, 55.0, 15.0, 0.0, "asphalt",
            ["broad_sweeper", "downhill", "cascade_view", "landmark_cascade", "scenery_cascade",
             "exclude_scenery_from_road"]),
        straight("timber_bridge", None, 15.0, -0.02, "asphalt",
                 ["bridge", "timber_bridge", "landmark_timber_bridge", "downhill", "speed_straight", "scenery_lake",
                  "exclude_scenery_from_bridge_corridor"]),
        straight("bridge_exit", 200.0, 15.0, -0.03, "asphalt",
                 ["bridge", "timber_bridge", "downhill", "speed_straight", "width_transition", "scenery_lake",
                  "exclude_scenery_from_bridge_corridor"]),
        arc("cascade_bend", 45.0, -50.0, 13.0, Y, "asphalt",
            ["tight_corner", "tight_medium_sequence", "cascade_view", "landmark_cascade",
             "scenery_cascade", "exclude_scenery_from_road"]),
        arc("forest_return", 88.0, None, 13.0, Y, "asphalt",
            ["medium_corner", "tight_medium_sequence", "width_transition", "forest", "scenery_forest",
             "exclude_scenery_from_road"], bank=0.0),
        straight("start_return", None, 16.0, 0.0, "asphalt", FINISH_TAGS + ["forest"]),
    ],
)

# Metro keeps its 0.1.0 section IDs and grid/gate tags so its scenery recipe
# keys stay stable; the geometry and the false rhythm tags changed.
METRO_START_TAGS = ["start_grid", "gate_start", "elevated_expressway", "speed_straight", "recovery",
                    "exclude_scenery_from_grid", "skyline_view", "landmark_skyline"]
METRO_FINISH_TAGS = ["start_grid", "gate_finish", "elevated_expressway", "speed_straight", "recovery",
                     "exclude_scenery_from_grid", "skyline_view", "landmark_skyline"]

METRO = Course(
    slug="metro_sunset",
    course_id="course.metro_sunset",
    revision=REVISION,
    turn_total_deg=360.0,
    segments=[
        straight("elevated_start", 180.0, 20.0, 0.0, "concrete", METRO_START_TAGS),
        straight("expressway", 280.0, 20.0, 0.0, "concrete",
                 ["elevated_expressway", "speed_straight", "acceleration_straight", "skyline_view",
                  "exclude_scenery_from_road"]),
        arc("skyline_sweep", 280.0, 90.0, 20.0, 0.0, "concrete",
            ["broad_sweeper", "elevated_expressway", "skyline_view", "landmark_skyline",
             "exclude_scenery_from_road"]),
        arc("crane_sweep", 300.0, 90.0, 19.0, 0.0, "concrete",
            ["broad_sweeper", "elevated_expressway", "downhill", "crane_view", "landmark_cranes",
             "exclude_scenery_from_road"]),
        straight("ship_approach", 300.0, 19.0, -0.04, "concrete",
                 ["sustained_descent", "downhill", "speed_straight", "width_transition", "ship_view",
                  "landmark_ship", "exclude_scenery_from_road"]),
        arc("docks_entry", 70.0, -50.0, 16.0, -0.04, "concrete",
            ["medium_corner", "tight_medium_sequence", "width_transition", "docks", "scenery_containers",
             "exclude_scenery_from_road"]),
        arc("docks_right", 40.0, 90.0, 12.0, 0.0, "asphalt",
            ["tight_corner", "tight_medium_sequence", "squeeze", "docks", "scenery_containers",
             "exclude_scenery_from_road"]),
        arc("docks_left", 60.0, -60.0, 11.0, 0.0, "asphalt",
            ["medium_corner", "tight_medium_sequence", "docks", "width_transition", "scenery_containers",
             "exclude_scenery_from_road"]),
        arc("docks_exit", 85.0, 40.0, 14.0, 0.0, "concrete",
            ["medium_corner", "tight_medium_sequence", "docks", "crane_view", "landmark_cranes",
             "exclude_scenery_from_road"]),
        straight("interchange_climb", 440.0, 14.0, 0.04, "concrete",
                 ["sustained_climb", "climb", "speed_straight", "interchange", "exclude_scenery_from_road"]),
        arc("interchange_sweep", 150.0, 70.0, 15.0, 0.06, "concrete",
            ["long_interchange_sweep", "broad_sweeper", "interchange", "crest", "exclude_scenery_from_road"]),
        straight("bridge_approach", 140.0, 15.0, -0.04, "concrete",
                 ["bridge", "suspension_bridge", "landmark_suspension_bridge", "speed_straight",
                  "exclude_scenery_from_bridge_corridor"]),
        straight("suspension_bridge", 260.0, 15.0, 0.0, "concrete",
                 ["bridge", "suspension_bridge", "landmark_suspension_bridge", "skyline_view", "speed_straight",
                  "exclude_scenery_from_bridge_corridor"]),
        arc("bridge_return", 130.0, None, 16.0, 0.0, "concrete",
            ["bridge", "suspension_bridge", "broad_sweeper", "downhill", "exclude_scenery_from_bridge_corridor"]),
        arc("harbor_sweeper", 200.0, -40.0, 16.0, -0.03, "concrete",
            ["broad_sweeper", "ship_view", "landmark_ship", "exclude_scenery_from_road"]),
        arc("crane_return", 60.0, 120.0, 16.0, Y, "concrete",
            ["medium_corner", "tight_medium_sequence", "crane_view", "landmark_cranes", "exclude_scenery_from_road"]),
        straight("skyline_return", None, 17.0, Y, "concrete",
                 ["tight_medium_sequence", "speed_straight", "elevated_expressway", "skyline_view",
                  "exclude_scenery_from_road"]),
        # Unbanked so the seam knots match in bank as well as width.
        arc("start_approach", 70.0, -90.0, 18.0, Y, "concrete",
            ["medium_corner", "tight_medium_sequence", "start_approach", "elevated_expressway", "recovery",
             "exclude_scenery_from_grid", "skyline_view"], bank=0.0),
        straight("finish_return", None, 20.0, 0.0, "concrete", METRO_FINISH_TAGS),
    ],
)

COURSES = [ALPINE, CANYON, STORMPEAK, EMERALD, METRO]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--plot-dir", type=Path)
    parser.add_argument("--only", action="append")
    args = parser.parse_args()
    known = [course.slug for course in COURSES]
    unknown = sorted(set(args.only or []) - set(known))
    if unknown:
        print("unknown course for --only: %s (known: %s)" % (", ".join(unknown), ", ".join(known)), file=sys.stderr)
        return 2
    failed = False
    for course in COURSES:
        if args.only and course.slug not in args.only:
            continue
        document, plan = build_document(course)
        screened = screen(document)
        text = json.dumps(document, indent=2) + "\n"
        path = ROOT / "content" / "courses" / (course.slug + ".json")
        record = {"course": course.slug, "knots": len(document["knots"]), **screened,
                  "free_grade": round(plan["free_grade"], 5),
                  "solved": {name: round(value, 3) for name, value in _solved(course, plan).items()}}
        print(json.dumps(record, sort_keys=True))
        if screened["problems"]:
            failed = True
        if args.plot_dir:
            args.plot_dir.mkdir(parents=True, exist_ok=True)
            plot(document, args.plot_dir / (course.slug + ".png"))
        if args.check:
            # Raw bytes: catalog, medal and Rush hashes are taken over bytes,
            # so a line-ending-only change must count as stale.
            if not path.exists() or path.read_bytes() != text.encode("utf-8"):
                print("STALE %s" % path, file=sys.stderr)
                failed = True
        else:
            path.write_bytes(text.encode("utf-8"))
    return 1 if failed else 0


def _solved(course, plan):
    out = {}
    for index, segment in enumerate(course.segments):
        if segment.kind == "straight" and segment.length is None:
            out[segment.name + ".length_m"] = plan["lengths_m"][index]
        if segment.kind == "arc" and segment.sweep is None:
            out[segment.name + ".sweep_deg"] = plan["sweeps_deg"][index]
    return out


if __name__ == "__main__":
    raise SystemExit(main())

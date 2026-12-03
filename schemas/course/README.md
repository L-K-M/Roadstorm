# Course scenery recipe contract (`roadstorm.course_scenery.v1`)

Job J35 (wave 1b, 2026-12-03). Owned paths: `schemas/course/**`,
`content/courses/scenery/**`, `src/course/course_scenery_source.gd` and
`tools/course_scenery_source_lab/**`. The contract is provisional.

One sidecar per course, `content/courses/scenery/<slug>.json`, sits beside the
road source `content/courses/<slug>.json`. It declares scenery without changing
road geometry. It covers:

- environment: palette ID and the three GAME_DESIGN palette words, time of
  day, weather, sky, fog and sun;
- generator overrides per station range (terrain, tunnel, barrier, bridge,
  tree, cliff);
- sign policy: braking warnings and chevrons before decision points;
- landmarks: ID, kind, station range, side, lateral offset, footprint, height
  and LOD distances, plus clearance when the landmark spans the road;
- spectacles: ID, kind, `continuous`, `zone_event` or `tracking` mode, and
  staging. Zone events and tracking subjects also carry a trigger zone and a
  cooldown;
- audio zones, camera hints, the start-grid section and parameters, and gate
  anchors with a maximum spacing;
- exactly three major set pieces, each naming its landmarks and spectacles.

## Files

| File | Role |
| --- | --- |
| `course_scenery.schema.json` | JSON Schema (draft 2020-12) for the structural contract |
| `validate_course_scenery.py` | Standard-library checker: strict text, schema subset, geometry-free semantics, GAME_DESIGN cross-check, canonical hash |
| `tests/test_course_scenery.py` | 33 unittest cases: 4 positive cases over the six recipes and 29 negative controls, including the missing-recipe check |
| `run_tests.sh` | Runs the checker over the six catalog courses, then the tests |

The engine-side authority is `src/course/course_scenery_source.gd`. It applies
the same structural rules and adds every rule that needs the sampled road.
`tools/course_scenery_source_lab/` checks that the schema's key sets and enums
equal the loader's constants, and that the Python and GDScript canonical
hashes agree.

## Station references

A reference names a road section and a position inside it, so a reshape that
keeps section IDs carries the reference with its section:

```json
{"section_id": "riviera.07_acceleration_straight", "fraction": 0.25}
{"section_id": "riviera.12_cliff_tunnel", "offset_m": 40.0}
{"station_m": 812.0}
```

The absolute form is a last resort. The loader lists every unkeyed reference,
and all six current recipes use none. A range is `{"from": ref, "to": ref}`.
It must run forward and never wraps across the start line.

The loader refuses the following references:

- **Stale:** the section ID is not in the current road. The refusal lists
  every such reference.
- **Out of range:** a fraction outside [0, 1], a negative station or offset,
  an offset longer than its section, or a station beyond the course length.

A recipe records `authored_against.road_revision`. A different current road
revision produces the warning `road_revision_changed`, not a refusal: keyed
references re-resolve and every geometric check reruns.

## Corridor and clearance rules (loader)

- **Corridor boxes:** each 2 m road sample (4 m at most) becomes a plan box.
  Its half width is `width/2 + 3 m`: the 2 m shoulder plus the 1 m barrier
  edge offset.
- **Roadside landmarks:** a `left` or `right` footprint may not touch any
  corridor box anywhere on the course. This also catches footprints that
  reach a different stretch of road.
- **Overhead landmarks:** an `overhead` landmark must span the corridor. Its
  underside must stay at least 6 m above the road surface wherever it
  overlaps a box.
- **Spectacles:** a roadside spectacle is staged beyond the corridor over its
  range. An overhead one needs 6 m of clearance.
- **Signs:** every section tagged `tight_corner` or `hairpin` needs a
  decision point. Decision points run in course order. Each braking warning
  must stand after the previous decision point. A declared direction that
  contradicts the section's net heading change by 10 degrees or more is
  refused; a smaller change is reported as `decision_geometry_weak`.
- **Grid:** the grid has at least 8 slots and lies inside the named section.
  That section must carry the `start_grid` tag. Each slot keeps 0.5 m to the
  road edge.
- **Gates:** gates are filled at most 100 m apart between authored anchors. An
  anchor inside the grid car span is refused. The resolution exposes the
  options that `CourseProgress.build_progress` consumes directly.

## Canonical hash

Canonical text has these rules:

- object keys are sorted and there is no whitespace;
- strings escape only quote, backslash and control characters;
- numbers are rounded to micro-units and printed as plain decimals without
  trailing zeros.

Recipe text is restricted to plain decimals with at most 6 fractional digits
and 15 digits in total. Exponent spellings are refused. Under these limits,
both implementations produce byte-identical canonical text.

## Not covered

- landmark sightlines to the next turn;
- spectacle motion paths;
- palette resolution, which belongs to the CourseLook owner;
- generator option value ranges;
- landmark meshes, terrain and water levels.

The recipes are not landmark art and are not M5.1 or M7.4 acceptance
evidence. Five of the six recipes are `stub` status.

# Course rhythm and tag contract laboratory

Laboratory for `CourseRhythmContract` (`src/course/course_rhythm_contract.gd`),
the pure PLAN M2.7 / T09 rhythm slice. It measures every authored section of a
closed `roadstorm.road_source.v1` course, checks each geometric feature tag
against a provisional threshold, and counts the GAME_DESIGN "Course acceptance
contract" requirements from verified features only. It drives no car, builds
no scene and claims no milestone acceptance.

## Run

```sh
python3 tools/course_rhythm_lab/run_validation.py
```

Options: `--godot <binary>` (default `$ROADSTORM_GODOT`, then `godot` on
`PATH`), `--source-root <tree>` (default this checkout; point it at an isolated
snapshot when the checkout is shared), `--work-root <dir>` (default
`work/course_rhythm_lab/`) and `--timeout <s>` per engine call (default 240).

The runner stages `project.godot`, `src/course/`, `content/courses/*.json` and
this lab into a fresh run directory with private `HOME`, `TMPDIR` and `XDG_*`
directories. The staged `project.godot` drops its `run/main_scene` line
because no scene is staged; both hashes are recorded. It then:

1. requires the exact engine version from `tools/toolchain/pin/engine.txt`;
2. imports the staged tree;
3. runs `validate_course_rhythm_lab.gd` in two separate processes and requires
   byte-identical summaries and reports;
4. runs `failure_probe.gd` and requires exit code 3.

Each run directory keeps every log, `lab_summary_pass*.json` (all course and
fixture reports), `course_rhythm_report_pass*.txt` (the per-section author
report) and `summary.json`.

Direct use: `godot --headless --path <tree> --script
res://tools/course_rhythm_lab/validate_course_rhythm_lab.gd -- --summary-out=<json>
--report-out=<txt>` after a private import.

## Files

| File | Role |
| --- | --- |
| `course_rhythm_checks.gd` | cases, broken fixtures, six-course summary and the text report formatter |
| `validate_course_rhythm_lab.gd` | headless entry point; exits 0 only when every check passes |
| `failure_probe.gd` | adds a false `tight_corner` tag to Metro Sunset's expressway straight and asserts, falsely, that the copy passes; exits 3 when the failure is detected |
| `expectations.json` | recorded verdict and must-detect findings for each catalog course |
| `run_validation.py` | staged, private, pinned-engine runner |

## Component API

```gdscript
static func evaluate(p_document: Variant, p_options: Variant = {}) -> Dictionary
```

`p_document` is a validated `RoadSourceDocument` for a closed route. Success
returns `{"ok": true, "code": 0, "code_name": "none", "error": "",
"diagnostic": {}, "report": {...}}`. Refusals carry `code`, `code_name`
(`bad_document`, `open_route_unsupported`, `bad_options`, `sampling_failed`,
`degenerate_plan_tangent`), `error`, `diagnostic` and `report: null`.

Every key of `DEFAULT_THRESHOLDS` may be overridden in `p_options`; unknown
keys, non-numbers, non-finite or negative values, fractional counts and
inconsistent class bounds are refused. The report (`roadstorm.course_rhythm_contract.v1`)
holds the resolved thresholds, a plan overview (turn counts, direction
alternations, single-direction-loop flag), the seven requirements with
verified instances and untagged geometric candidates, the grid zone, every
section's measurements, tag checks and supported tags, and the findings.

## Measurements

The source is sampled with `RoadArcSampler.build_uniform_table` (1 m default).

* Plan radius is the heading change over a 10 m horizontal window. Signed
  turning (left positive) telescopes over the authored end tangents, so it is
  exact. Turns are maximal runs of plan radius below 400 m; a turn belongs to
  the section holding its apex, and its part inside each section it crosses is
  also recorded as a segment. Direction alternations count sign changes
  between turns of at least 8 degrees.
* Width comes from the authored knots (linear per span).
* Elevation and grade come from the anchors and the sampled `grade_dy_ds`.
  Crests and compressions are runs of vertical radius below 2000 m.
* The grid zone is the `CourseProgress` default 2x4 grid behind the closed
  start/finish line (4 rows x 7 m + half a 4.8 m car = 30.4 m) plus a 50 m
  launch zone after the line.

## Provisional thresholds (`rhythm_thresholds.provisional.v1`)

| Tag or requirement | Verified when |
| --- | --- |
| `tight_corner` | a turn of at least 30 degrees with minimum radius at most 47.5 m |
| `medium_corner` | a turn of at least 30 degrees, radius in (47.5, 92.5] m |
| `broad_sweeper` | a turn of at least 30 degrees, radius in (92.5, 400] m |
| tight/medium sequence | a run of sections tagged `tight_corner`, `medium_corner` or `tight_medium_sequence` holds at least two tight/medium corners of 30 degrees with at least one direction alternation |
| `acceleration_straight` | the tagged run contains at least 250 m at radius 400 m or more |
| `width_transition` | the authored width changes by at least 2 m across the section |
| `sustained_climb` / `sustained_descent` | the tagged run changes elevation by at least 10 m at a mean grade of at least 3% |
| `crest` / `compression` | a convex / concave vertical curve with its apex in the section changes grade by at least 4 points |
| `speed_straight`, `squeeze`, `climb`, `downhill` | 100 m straight; width at most 12 m; at least 1 m rise; at least 1 m drop |
| start grid | the grid and launch zone have radius of at least 400 m, at most 5 degrees heading change, at least 7.4 m width (two cars at 3.2 m plus 1 m margins) and are covered by `start_grid` tags |
| counts | 2 broad sweepers, 2 tight/medium sequences, 1 acceleration straight, 2 width transitions, 1 sustained climb or descent, 1 crest or compression |

Corner bands sit midway between the BENCHMARKS fixture radii (hairpin 30 m,
esses 65 m, sweeper 120 m), so an authored 45 m corner is not decided by
Bezier approximation error. None of these values has been validated against
car pace or handling.

## Verdict policy

A course fails on any `failure` finding:

* `requirement_unmet`: a contract count is not reached by verified features;
* `plan_tag_unsupported`: a corner, sequence or acceleration-straight tag is
  false. These tags define the signed turn zones that drift scoring and
  course-aware driving consume;
* `grid_does_not_fit`, `grid_zone_not_straight`, `grid_zone_narrow`,
  `grid_zone_untagged`, `grid_tag_outside_zone`.

`profile_tag_unsupported` findings (width, climb/descent, crest/compression,
speed straight, squeeze, climb, downhill) are `advisory`: the tag is false and
the hint says how to fix it, but a surplus false profile tag does not fail the
course while its requirement is met by other verified sections. Scenery,
landmark, surface and metadata tags are listed as unchecked.

## Cases

* Riviera passes, recovers its authored arc radii (within 3%) and sweeps
  (within 0.05 degrees), and reports only advisory findings.
* Broken fixtures, each failing for exactly the injected reason:
  * a straight tagged tight: Riviera with `tight_corner` added to the 500 m
    cliff climb straight;
  * a convex oval tagged as esses: an original rounded rectangle of four
    60 m left corners whose first two corners carry `tight_medium_sequence`;
  * a grid in a bend: Riviera rotated so the start line sits at the exit of
    the 120 m return sweeper, with the `start_grid` tags moved accordingly.
* The six catalog courses match `expectations.json`.
* Every course re-evaluates to an identical canonical hash.
* Refusals, option overrides, purity (the document and later reports are not
  altered) and agreement of the grid zone with `CourseProgress` slot stations.

## Updating expectations

`expectations.json` records today's verdicts. A reshape or retag that changes
a course's verdict or removes a must-detect finding fails the six-course case
until its entry is updated in the same change, so a fix is visible rather
than silent. Read the per-section report to see what to change.

## Limits

Geometry only. No car is driven, so the thresholds are authoring targets, not
handling validation. Overhead clearance, self-intersection, banking limits,
gates, anchors and scenery are left to the existing course validators. Open
routes are refused. The lab is not yet registered in CI.

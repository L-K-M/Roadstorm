# Course-progress laboratory

This directory is the standalone validation laboratory for the M2.2
course-progress slice. It checks `CourseProgress.build_progress()` in
`src/course/course_progress.gd` against original lab fixtures and meaningful
in-memory refusals. It consumes an already built
`roadstorm.road_frame_table.v1` table from `RoadTransportFrame` and produces
ordered progress samples, ordered unique checkpoint gates, a sector partition,
ordered on-road reset anchors and a deterministic start-grid ordering. It does
not build meshes, run physics, time a race, check runtime occupancy, or claim
M2.2 acceptance.

This is provisional M2.2 progress/checkpoint work. It does not implement race
state, lap timing, gate crossing evaluation, recovery execution, AI line or
speed hints, minimaps, course authoring, clearance/intersection validation, or
course-quality gates, and it does not claim milestone acceptance.

## Files

| File | Role |
| --- | --- |
| `fixtures/course_progress_open_straight.json` | original 40 m level straight, zero bank |
| `fixtures/course_progress_open_bend.json` | original 60 m straight-then-right-angle course with authored bank |
| `fixtures/course_progress_closed_rounded.json` | original rounded non-planar closed fixture with a measurable residual roll |
| `course_progress_checks.gd` | positive, ordering, uniqueness, closure, monotonic, sector-partition, anchor-placement, grid, refusal and determinism checks |
| `validate_course_progress_lab.gd` | headless `SceneTree` validator entry point |
| `failure_probe.gd` | deliberate failing-check control; exits 3 when detection works |
| `run_validation.sh` | frozen-source, private-cache, shared-lock runner |

The closed fixture uses the same original rounded non-planar loop geometry as
`tools/road_frame_lab/fixtures/road_frame_closed_loop_rounded.json`, with a
progress-lab `course_id`, so the closure behaviour is shared evidence rather
than a second unrelated loop.

## Source dependencies

The progress builder consumes the public `RoadTransportFrame.FrameTable` shape
(`src/course/road_transport_frame.gd`) and its ordered frames. It requires an
already built open or closed table; it never parses JSON, rebuilds or mutates
the arc table, or reads the authored source. `src/course/road_arc_sampler.gd`
and `src/course/road_source.gd` are used by the lab to build the input tables.
The frame layer's own transport and closure contracts are unchanged.

## Progress API

`CourseProgress` is a `RefCounted` utility class.

```gdscript
static func build_progress(p_table: Variant, p_options: Variant = {}) -> Dictionary
```

On success:

```gdscript
{"ok": true, "code": 0, "code_name": "none", "error": "", "diagnostic": {}, "progress": Progress}
```

On failure, a structured refusal with no partial result:

```gdscript
{"ok": false, "code": <Refusal>, "code_name": "<name>", "error": "...",
 "diagnostic": {...}, "progress": null}
```

`CourseProgress.refusal_name(code)` maps a code to its stable name.

`Progress` exposes read-only `schema` (`roadstorm.course_progress.v1`),
`frame_table_schema`, `course_id`, `revision`, `closed`, `lap_length_m`,
`wrap_count`, `seam`, `progress_samples`, `gates`, `sectors`, `reset_anchors`,
`start_grid`, count accessors, `options`, the policy strings, indexed
`progress_sample(i)`, `gate(i)`, `sector(i)`, `reset_anchor(i)`, `summary()`
and `to_dictionary()`. Container accessors return mutable copies of plain data;
nested result objects expose read-only properties and `to_dictionary()`.
GDScript cannot fully hide a private member from `Object.set`; wholesale
replacement remains the documented residual mutation path.

Options (all optional):

| Option | Default | Meaning |
| --- | --- | --- |
| `gate_spacing_m` | `100.0` | generated gate spacing; start line, every spacing, course end |
| `gate_stations_m` | absent | authored ordered gate stations; must start at 0, end at the course end, be finite, in range and strictly increasing |
| `sector_count` | `4` | equal-length sectors partitioning the course |
| `reset_anchor_spacing_m` | `50.0` | anchor candidate spacing along the course |
| `grid_columns` | `2` | start-grid columns |
| `grid_rows` | `4` | start-grid rows |
| `grid_column_spacing_m` | `3.2` | column-centre spacing |
| `grid_row_spacing_m` | `7.0` | row spacing |
| `grid_max_slots` | `8` | maximum grid slots |

## Policies

Progress. One sample per frame in table order. `station_s` is the frame
station, `lap_offset_m` is 0 for the first lap, `progress_m = lap_offset_m +
station_s`, and `progress_fraction = progress_m / total_length_m`. Stations and
progress are strictly increasing. A closed table wraps exactly once: the seam
start is station 0, the seam end is station `total_length_m`, and `wrap_count`
is 1. An open table has `wrap_count` 0.

Gates. Ordered by station and unique by station. Generated gates use the start
line, every `gate_spacing_m` and the course end. Authored gates are validated:
a duplicate station is refused with `duplicate_gate`, a non-increasing station
with `gate_order_invalid`, and a nonfinite, out-of-range or wrong-endpoint
station with `bad_gate`. Gate poses use the nearest frame. The design's "at
most 100 m apart" and before/after shortcut, hairpin, jump and crossing rules
are course-validation gates (M2.3/M2.7), not this pure slice.

Sectors. `sector_count` equal-length sectors partition `[0, total_length_m]`.
Boundary k is `k * total_length_m / sector_count`; sector k owns
`[boundary_k, boundary_{k+1})`; the last sector ends at the course end. For a
closed table the first and last boundaries are the same physical seam line at
stations 0 and `total_length_m`; they still partition exactly one lap.

Reset anchors. Generated every `reset_anchor_spacing_m`, snapped to the
nearest frame and deduplicated by frame, so they are ordered and unique. Each
is on the centreline (`lateral_m = 0`) with at least
`MIN_ANCHOR_EDGE_CLEARANCE_M` (0.5 m) of edge clearance, a valid transported
pose and a backward recovery direction. The component never moves a car; runtime
occupancy checks and the actual recovery search are later slices.

Start grid. `grid_columns` by `grid_rows`, column-centre spacing
`grid_column_spacing_m` and row spacing `grid_row_spacing_m`, at most
`grid_max_slots`. Slot 0 is pole. A closed table places rows behind the
start/finish line on the table; an open table places them behind the start line
by extrapolating the first frame's pose, because the table has no samples
before station 0. `participant_order` is the deterministic pole-first order. A
gate whose station lies inside a grid car's station span is refused with
`gate_in_grid`.

Stable refusal codes: `bad_table`, `table_inconsistent`, `too_few_frames`,
`bad_frame`, `nonmonotonic_stations`, `nonfinite_derived_state`, `bad_options`,
`bad_gate`, `duplicate_gate`, `gate_order_invalid`, `bad_sector_count`,
`bad_grid`, `gate_in_grid`, `reset_anchor_off_road`,
`reset_anchor_unrecoverable`, `closed_seam_mismatch`.

## Validation coverage

The validator runs 7 cases and 2219 checks in one pinned-engine cohort:

- `open_progress_gates_sectors_anchors_grid`: the 40 m open straight at 5 m
  spacing (9 frames) builds; progress is strictly monotonic and preserves every
  frame field; default gates are start and finish; four sectors partition the
  course; anchors at the start and finish are on the road; the 2x4 grid has
  eight ordered slots behind the start line with documented clearance.
- `closed_wrap_once_and_seam`: the rounded closed fixture at 8 m spacing (18
  frames, 132.642554263036 m) builds; `wrap_count` is 1, the seam start/end
  are stations 0 and the lap length, the seam frames coincide within the
  transport tolerances, and the gate list spans exactly one lap. Progress,
  gates, sectors, anchors and grid all pass.
- `authored_gate_order_and_duplicates`: a valid authored gate list is accepted
  and preserved; a reversed list is refused with `gate_order_invalid`; adjacent
  and final duplicate stations are refused with `duplicate_gate`; out-of-range,
  missing-finish, nonfinite and single-gate lists are refused with `bad_gate`;
  a closed authored list spanning exactly one lap is accepted.
- `sector_partition_and_anchor_placement`: the 60 m open bend at 2.5 m spacing
  with three sectors, 10 m gates and 7.5 m anchors; sector lengths sum to the
  course length, every gate gap respects the spacing, and every anchor is on
  the road with the documented clearance and backward recovery direction.
- `gate_generation_spacing_and_endpoints`: 15 m gates on the straight are
  exactly `[0, 15, 30, 40]`; a 1000 m spacing collapses to start and finish; a
  20 m spacing on the closed loop stays ordered, unique, within spacing and
  spans exactly one lap.
- `malformed_input_refusals`: null and wrong-object input, unknown options,
  zero/negative spacing, out-of-range sector and grid counts, a gate inside the
  grid car span, a single-frame table, nonmonotonic stations, a missing frame
  key, a nonfinite position, a non-unit forward, a narrow road that refuses an
  anchor and the grid, and a broken closed seam.
- `deterministic_repeat_and_copy_safety`: repeated builds serialize
  identically; mutating copied gate/sample/grid containers and dictionaries
  cannot rewrite the stored result; later input frame mutation cannot rewrite
  the completed result.

The deliberate failure probe prints `COURSE_PROGRESS_FAILURE_PROBE` with two
checks and one intentional failure, then exits the distinctive rc 3. A zero
exit would mean failing checks are not detectable.

## Run

From the repository root, using the publisher-pinned engine and the shared
coordinator lock:

```sh
sh tools/course_progress_lab/run_validation.sh \
  --project . \
  --godot godot \
  --lock work/agents/coordinator/godot-test.lock \
  --work-root work/course_progress_lab \
  --lock-wait 300 --outer-timeout 180 \
  --log work/course_progress_lab/validator.log \
  --summary-out work/course_progress_lab/summary.json \
  --evidence-out work/course_progress_lab/evidence.txt \
  --keep-scratch
```

Without `--source-sha`, the runner freezes the selected checkout's current
committed `HEAD`, so a normal run validates the pipeline you actually have
rather than a stale hard-coded revision. `--source-sha COMMIT` (or
`ROADSTORM_COURSE_PROGRESS_SOURCE_SHA`) pins an exact historical candidate for
reproduction. The resolved source SHA, the `project_head_sha`, the
`source_sha_source` (`project_head` or `explicit`), and the archive SHA-256 are
recorded in the evidence.

`--work-root`, when supplied, must resolve under the repository's ignored
`work/` tree; otherwise the runner uses a fresh temporary directory. A normal
run removes its scratch directory and only reports PASS when that removal
verified successfully. `--keep-scratch` preserves the frozen stage, logs and
private cache.

The runner:

- exports a plain frozen `git archive` source tree without mutating Git;
- overlays only `src/course/course_progress.gd` and files under
  `tools/course_progress_lab/` from the selected checkout;
- records the source SHA, archive SHA-256, per-file overlay SHA-256 values and
  combined overlay-manifest SHA-256, and verifies staged overlay hashes match
  the source overlay;
- uses private `HOME`, `TMPDIR`, `XDG_CACHE_HOME`, `XDG_CONFIG_HOME` and
  `XDG_DATA_HOME` directories and never writes the live checkout's `.godot/`;
- verifies the engine prints the publisher-pinned
  `4.7.2.stable.official.ed1daf0bf`;
- serializes the bounded version/import/validator/probe sequence on the shared
  coordinator lock, closing the lock fd in every child and watchdog;
- bounds every engine call with `timeout -k 5` and the runner's outer watchdog,
  stops only the exact recorded child PID if a call times out, and fails rather
  than passing when that happens;
- verifies the validator schema, case counts, per-case passes and zero failed
  checks, then requires the probe's distinctive rc 3 and `pass:false`;
- removes the scratch directory and verifies the removal before PASS.

## Output contract and exit codes

The validator prints one `COURSE_PROGRESS_LAB_CASE` line per case, then
`COURSE_PROGRESS_LAB_SUMMARY` and `CHECKS_TOTAL=n CHECKS_FAILED=n`. With
`--summary-out`, the full summary JSON
(`roadstorm.course_progress_lab.summary.v1`) is copied to that path when
validation passes. The probe prints `COURSE_PROGRESS_FAILURE_PROBE`
(`roadstorm.course_progress_lab.failure_probe.v1`) and exits 3.

Runner exit codes:

- `0`: import succeeded, the summary and case gates held with zero failed
  checks, the failure probe exited rc 3 with `pass:false`, and scratch cleanup
  verified (or `--keep-scratch` was given);
- `1`: a validation, summary, probe or cleanup gate failed, or a child had to be
  stopped at the timeout;
- `2`: unsafe arguments, missing tools, an unusable engine, an engine-version
  mismatch, or an archive/overlay failure.

## Limits

This laboratory evaluates the pure course-progress table only. It does not
implement race state, lap timing, gate crossing evaluation, recovery execution,
AI line/speed hints, minimaps, meshes, collision, clearance, intersections,
overpasses, course authoring, drivability or course-quality gates. The design's
100 m gate-spacing rule, gate placement around features, grid straightness and
runtime anchor occupancy are later validation/slice work. The fixtures are
original lab data, not the Riviera Run route. No M2.2 or milestone acceptance is
claimed.

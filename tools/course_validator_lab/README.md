# Course-validation laboratory

This directory is the standalone validation laboratory for the pure M2.3
course-validation slice. It checks `CourseValidator.validate()` in
`src/course/course_validator.gd` against original lab fixtures, real
`RoadTransportFrame` tables, real `RoadStripBaker` bakes and meaningful
in-memory refusals. It validates course contracts that need no scene: station
monotonicity, closed seam closure, bake/table agreement, gate and runoff
legality, road and overhead clearance, and reset-anchor placement. It builds
no race state, runs no physics, times nothing, and claims neither M2.3 nor
milestone acceptance.

## Files

| File | Role |
| --- | --- |
| `fixtures/course_validator_open_straight.json` | original 40 m level straight, 12 m wide, zero bank |
| `fixtures/course_validator_open_bend.json` | original smooth 90-degree bend with approach and exit straights, 12 m wide |
| `fixtures/course_validator_closed_loop.json` | original rounded non-planar closed loop, 12 m wide, small authored bank |
| `course_validator_checks.gd` | positive, contract, refusal and determinism checks |
| `validate_course_validator_lab.gd` | headless `SceneTree` validator entry point |
| `failure_probe.gd` | deliberate failing-check control; exits 3 when detection works |
| `run_validation.sh` | frozen-source, private-cache, shared-lock runner |

The open bend is authored as a genuine rounded turn: the middle cubic span
approximates a quarter circle of radius 20 m between two straights, so the
strip baker accepts its winding at every tested spacing. A sharp-cornered
two-span bend would flip the strip triangles and is not a valid course input.

## Source dependencies

The validator consumes the public shapes of
`roadstorm.road_frame_table.v1` (`src/course/road_transport_frame.gd`) and
`roadstorm.road_strip_bake.v1` (`src/course/road_strip_baker.gd`), and reuses
`CourseProgress` (`src/course/course_progress.gd`) for gates, sectors, reset
anchors and the start grid. It never parses JSON, rebuilds or mutates a source,
or reads the authored route. The frame transport, strip baker and
course-progress layers are unchanged.

## Validator API

`CourseValidator` is a `RefCounted` utility class.

```gdscript
static func validate(p_table: Variant, p_bake: Variant, p_options: Variant = {}) -> Dictionary
```

On success:

```gdscript
{"ok": true, "code": 0, "code_name": "none", "error": "",
 "diagnostic": <validation summary>, "validation": Validation}
```

On failure, a structured refusal with no partial result:

```gdscript
{"ok": false, "code": <Refusal>, "code_name": "<name>", "error": "...",
 "diagnostic": {...}, "diagnostic_contracts": {...}, "validation": null}
```

`CourseValidator.refusal_name(code)` maps a code to its stable name. Codes
1-16 deliberately share their names with `CourseProgress.Refusal`; the
validator-only codes are `bad_bake` (20), `bake_inconsistent` (21),
`bake_mismatch` (22), `narrow_road` (23),
`overhead_clearance_violation` (24) and `runoff_missing` (25).

`Validation` exposes read-only `schema` (`roadstorm.course_validation.v1`),
`frame_table_schema`, `bake_schema`, `course_id`, `revision`, `closed`, table
and bake counts, gate/sector/anchor counts, `contract_ids`, `contracts`,
`findings`, `unchecked`, `options`, `progress`, indexed `contract(id)`,
`summary()` and `to_dictionary()`. Contract and finding accessors return
copies, so mutating them cannot rewrite the stored result.

Options (all optional):

| Option | Default | Meaning |
| --- | --- | --- |
| `car_envelope_m` | `{length: 4.8, width: 2.2, height: 1.8}` | largest initial car envelope (TECHNICAL_DESIGN) |
| `clearance_margin_m` | `1.0` | documented laboratory clearance margin (`handling_lab_data.CLEARANCE_MARGIN_M`) |
| `required_runoff_after_finish_m` | `0.0` | minimum drivable continuation required after the final gate |
| `gate_spacing_m`, `gate_stations_m`, `sector_count`, `reset_anchor_spacing_m`, grid options | CourseProgress defaults | passed through to `CourseProgress` unchanged |

## Policies

Stations. Frame stations are finite, strictly increasing, start at 0 and end
at `total_length_m`.

Seam closure. A closed table's ordered seam pair coincides in position,
forward tangent, width and bank within the transport closure tolerances, and
its seam record identifies frames 0 and n-1 at stations 0 and the total
length. An open table passes this contract trivially.

Bake integrity. The bake must belong to this exact table: schema,
course/revision and closed flag match; `chunk_count` partitions
`segment_count` at the recorded chunk size; every chunk starts at its ordered
segment, holds exactly its share, and carries one record per segment; every
global segment record matches its frame's station interval and
section/surface metadata; and every baked row matches
`position +/- right * width/2` with the frame `up` normal and the documented
lateral/station UVs. Both open and cyclic closed bakes are checked.

Gates. Produced by `CourseProgress`: ordered by station, unique, first at the
start line, last at the course end, and none inside the start-grid car span.
The design's at-most-100 m spacing rule and feature-adjacent gate rules remain
M2.7 course-quality gates.

Runoff. Available post-final-gate runoff is the table length beyond the final
gate plus, for a closed table, one wrapped lap. The caller states the required
minimum. A pure open table whose finish gate is its last station measures
zero; off-table runoff cannot be proven from table metadata and is reported
in `unchecked`. The lab proves both directions: an open table asked for 10 m
is refused with `runoff_missing`, and a closed loop meets 10 m by wrapping.

Road clearance. At every frame sample the road half-width leaves at least
`clearance_margin_m` outside the authored largest car half-width.

Overhead clearance. The frame up vector must be unit, orthogonal,
right-handed and never downward, and the envelope box corners must stay finite
with every top corner above its bottom corner along up. Tunnel, bridge and
scenery obstructions are not representable in a frame table and are reported
as unchecked rather than guessed.

Reset anchors. Every `CourseProgress` anchor lies on the centreline of its
frame, carries at least `MIN_ANCHOR_EDGE_CLEARANCE_M` (0.5 m) of edge
clearance, matches its frame pose and reports the backward recovery direction.
Runtime occupancy is reported as unchecked.

`unchecked` also lists illegal intersections/self-crossings, scenery in
driving space, barrier/recovery metadata, curvature/stopping-distance/jump
landing/bank-and-grade limits, tagged rhythm features and runtime anchor
occupancy.

## Validation coverage

The validator runs 5 cases and 416 checks in one pinned-engine cohort:

- `open_straight_positive` (94 checks): the 40 m open straight at 5 m spacing
  (9 frames) and k=3 bake (3 chunks); all eight contracts pass, clearance is
  measured at 4.9 m, default gates are start and finish, four sectors, two
  anchors, and the open-table runoff gap is reported as unchecked.
- `closed_loop_positive` (83 checks): the rounded closed loop at 8 m spacing
  (18 frames, 132.642554263036 m, 17 unique rows) and k=5 bake (4 chunks);
  seam position/tangent/width/bank errors are within transport tolerance,
  cyclic chunk coverage and closure-row geometry agree, the grid sits behind
  the seam, and post-finish runoff equals one wrapped lap.
- `authored_gates_and_grid` (46 checks): a five-gate authored list on the
  smooth bend is accepted and preserved; reversed order gives
  `gate_order_invalid`, a duplicate gives `duplicate_gate`, an out-of-range
  station gives `bad_gate`; on the closed loop a gate 7 m behind the seam is
  inside the start-grid car span and gives `gate_in_grid`, while a gate 2 m
  ahead of the grid validates.
- `negative_controls` (175 checks): null and wrong-object table/bake inputs;
  unknown option, negative margin/runoff, zero envelope width; a bake from
  another course (`bake_mismatch`); mutated bake segment records and bake mesh
  rows (`bake_inconsistent`); a 4 m and a 0.9 m road (`narrow_road`, so the
  clearance check bites before any anchor/grid refusal); a downward but
  right-handed frame up (`overhead_clearance_violation`); nonmonotonic
  stations, a non-zero first station, a missing frame key, a non-unit forward
  and a nonfinite position; an open table asked for 10 m runoff
  (`runoff_missing`); and a broken closed seam (`closed_seam_mismatch`). A
  fresh closed loop meeting the same 10 m runoff requirement validates.
- `determinism_and_copy_safety` (18 checks): repeated validations serialize
  identically; contract, options and unchecked accessors return copies; and
  later mutation of the input frame table cannot rewrite the completed result.

The deliberate failure probe prints `COURSE_VALIDATOR_FAILURE_PROBE` with two
checks and one intentional failure, then exits the distinctive rc 3. A zero
exit would mean failing checks are not detectable.

## Run

From the repository root, using the publisher-pinned engine and the shared
coordinator lock:

```sh
sh tools/course_validator_lab/run_validation.sh \
  --project . \
  --godot godot \
  --lock work/agents/coordinator/godot-test.lock \
  --work-root work/course_validator_lab \
  --lock-wait 300 --outer-timeout 120 \
  --log work/course_validator_lab/validator.log \
  --summary-out work/course_validator_lab/summary.json \
  --evidence-out work/course_validator_lab/evidence.txt
```

`--godot` and `ROADSTORM_GODOT` override the engine; the runner prefers
`godot` on `PATH` and otherwise falls back to the recorded coordinator
toolchain binary. Without `--source-sha`, the runner freezes the selected
checkout's current committed `HEAD`, so a normal run validates the pipeline
you actually have rather than a stale hard-coded revision. `--source-sha
COMMIT` (or `ROADSTORM_COURSE_VALIDATOR_SOURCE_SHA`) pins an exact historical
candidate. The resolved source SHA, `project_head_sha`, `source_sha_source`
(`project_head` or `explicit`) and the archive SHA-256 are recorded in the
evidence.

The private stage defaults to the ignored `work/course_validator_lab`
directory; `--work-root` must still resolve under the repository's ignored
`work/` tree. A normal run removes its scratch directory and only reports PASS
when that removal verified successfully. `--keep-scratch` preserves the
frozen stage, logs and private cache.

The runner:

- exports a plain frozen `git archive` source tree without mutating Git;
- overlays only `src/course/course_validator.gd` and files under
  `tools/course_validator_lab/` from the selected checkout;
- records the source SHA, archive SHA-256, per-file overlay SHA-256 values and
  combined overlay-manifest SHA-256, and verifies staged overlay hashes match
  the source overlay;
- uses private `HOME`, `TMPDIR`, `XDG_CACHE_HOME`, `XDG_CONFIG_HOME` and
  `XDG_DATA_HOME` directories and never writes the live checkout's `.godot/`;
- verifies the engine prints the publisher-pinned
  `4.7.2.stable.official.ed1daf0bf` recorded in `tools/toolchain/pin/engine.txt`;
- serializes the bounded version/import/validator/probe sequence on the shared
  coordinator lock with `/usr/bin/lockf -k`, closing the lock fd in every child
  and watchdog;
- bounds every engine call with `timeout -k 5`, clamps the outer timeout to
  120 s, stops only the exact recorded child PID if a call times out, and fails
  rather than passing when that happens;
- verifies the validator schema, case counts, per-case passes and zero failed
  checks, then requires the probe's distinctive rc 3 and `pass:false`;
- removes the scratch directory and verifies the removal before PASS.

## Output contract and exit codes

The validator prints one `COURSE_VALIDATOR_LAB_CASE` line per case, then
`COURSE_VALIDATOR_LAB_SUMMARY` and `CHECKS_TOTAL=n CHECKS_FAILED=n`. With
`--summary-out`, the full summary JSON
(`roadstorm.course_validator_lab.summary.v1`) is copied to that path when
validation passes. The probe prints `COURSE_VALIDATOR_FAILURE_PROBE`
(`roadstorm.course_validator_lab.failure_probe.v1`) and exits 3.

Runner exit codes:

- `0`: import succeeded, the summary and case gates held with zero failed
  checks, the failure probe exited rc 3 with `pass:false`, and scratch cleanup
  verified (or `--keep-scratch` was given);
- `1`: a validation, summary, probe or cleanup gate failed, or a child had to
  be stopped at the timeout;
- `2`: unsafe arguments, missing tools, an unusable engine, an engine-version
  mismatch, or an archive/overlay failure.

## Limits

This laboratory evaluates the pure frame-table and bake contracts only. Scene
integration, collision queries, actual car motion, runtime anchor occupancy,
illegal intersections, scenery in driving space, barriers, jump landing space,
curvature/stopping-distance/bank-and-grade limits, tagged course-rhythm
features and course quality gates are separate work. The fixtures are original
lab data, not the Riviera Run route. No M2.3 or milestone acceptance is claimed.

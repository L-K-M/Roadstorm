# Riviera Run graybox route laboratory

This directory is the standalone laboratory for the authored Riviera Run
graybox route. It parses `content/courses/riviera_run.json`
(`roadstorm.road_source.v1`), builds it through the committed
`RoadSourceDocument -> RoadArcSampler -> RoadTransportFrame -> RoadStripBaker`
pipeline, runs `CourseProgress` and `CourseValidator`, measures the route's
road-rhythm features, reports a deterministic stock reference lap band
estimate, proves the overpass and blocked-anchor course fixtures, and drives a
measured flying reference lap through the ordinary `DriveLab`
motor/gearbox/`MotorBodyAdapter` path. It claims neither M2.5 nor milestone
acceptance.

## Files

| File | Role |
| --- | --- |
| `content/courses/riviera_run.json` | authored closed graybox route, 18 knots/spans, 3.600 km measured |
| `generate_riviera_run.py` | deterministic standard-library provenance generator for the route |
| `riviera_lab_checks.gd` | source, pipeline, progress, validation, feature, lap-band and course-fixture checks |
| `riviera_reference_lap_driver.gd` | physical reference-lap driver on the real `DriveLab` motor path |
| `validate_riviera_lab.gd` | headless `SceneTree` entry point for the pure laboratory |
| `validate_riviera_reference_lap.gd` | headless `SceneTree` entry point for the physical reference lap |
| `fixtures/overpass_fixture.json` | bridge-span overhead-clearance fixture (clear and low spans) |
| `fixtures/blocked_anchor_fixture.json` | reset-anchor occupancy fixture (occupied and clear proxy cars) |
| `failure_probe.gd` | deliberate failing-check control; exits 3 when detection works |
| `run_validation.sh` | frozen-source, private-cache, shared-lock runner |

The route is a closed loop with the start/finish line on the west coastal
straight. Its authored rhythm is: a broad coastal sweeper, a village
right-left-right squeeze, a flat acceleration straight, a cliff climb, a crest,
a cliff tunnel, a cliffside left-right-left sequence, a sea-view downhill
straight and a broad return sweeper. Width runs 10-16 m, bank stays within
+/-6 degrees, and the measured grade stays within -4.4/+9.0 percent.

## Source dependencies

The laboratory consumes the public shapes of the committed pipeline only:

- `src/course/road_source.gd` (`roadstorm.road_source.v1` parser and document),
- `src/course/road_arc_sampler.gd` (`roadstorm.road_arc_table.v1`),
- `src/course/road_transport_frame.gd` (`roadstorm.road_frame_table.v1`),
- `src/course/road_strip_baker.gd` (`roadstorm.road_strip_bake.v1`),
- `src/course/course_progress.gd` (`roadstorm.course_progress.v1`),
- `src/course/course_validator.gd` (`roadstorm.course_validation.v1`).

It never mutates the pipeline, the source document or Git state.

## Pipeline and options

The laboratory samples the closed route at 2.0 m, bakes the closed strip in
chunks of at most 64 segments, and derives progress with a 100 m gate spacing,
four sectors, a 50 m reset-anchor spacing and a 2x4 start grid. Validation uses
the default largest initial car envelope (4.8 x 2.2 x 1.8 m), the documented
1.0 m clearance margin and zero required post-finish runoff.

## Reported measurements

The summary schema is `roadstorm.riviera_lab.summary.v1`. Alongside the case
results it reports:

- the measured lap length, sample count, sample spacing and arc-length error
  estimate;
- the closed seam position, tangent, width and bank errors and the residual
  roll before and after closure correction;
- the gate count, sector partition, reset-anchor count and start-grid slots;
- the bake chunk, segment, triangle and shared-boundary counts;
- every course-validation contract result, the aggregated findings and the
  explicit unchecked-contract list;
- measured broad-sweeper and tight/medium radii, acceleration-straight length,
  width-transition count, maximum and minimum grade, climb and descent run
  lengths, crest detection and the three landmark-zone station ranges;
- the stock reference lap band estimate;
- the overpass fixture clearances and the blocked-anchor occupancy results.

The physical reference-lap summary schema is
`roadstorm.riviera_reference_lap.summary.v1`. It reports the measured lap time,
four sector splits, every ordered gate crossing time, the minimum edge
clearance (for the balanced-starter car and for the largest initial envelope),
contact/wall tick counts and samples, the limiting section, and the measured
band against the design's initial 75-95 s aim.

## Stock reference lap band estimate

The lap band is a deterministic point-mass estimate, not a measured
`CalibrationDriver` record. It uses the provisional balanced-starter (Comet)
parameters from `content/cars/starter/comet.json`: a 222 km/h (61.67 m/s) top
speed, the authored acceleration curve, 9.0 m/s^2 braking and the route's
measured curvature and grade. Corner speeds use a lateral-acceleration
assumption; the conservative run uses 7.5 m/s^2 and the aggressive run uses
10.5 m/s^2, bracketing the handling-fixture entries. A forward acceleration
pass and a backward braking pass are iterated around the loop, then the lap
time is integrated. The physical lower bound `length / top_speed` is reported
separately. The band is an authoring estimate and is not final art or a
reference record.

## Validation coverage

The laboratory runs 11 cases and 363 checks in one pinned-engine cohort:

- `source_contract` (36 checks): schema, identity, closure flag, knot/section/
  span counts, width and bank bands, required landmark/start/gate/recovery/
  line/speed/scenery tags, grouped route metadata, and canonical
  re-serialization.
- `arc_table` (18 checks): closed uniform table, spacing, sample count, 3.6 km
  length band, monotonic stations, ordered seam pair.
- `frame_transport` (17 checks): closed frame table, seam closure within the
  transport tolerances, residual-roll correction, monotonic stations, width
  and bank bands, upward frame check.
- `strip_bake` (12 checks): closed cyclic bake, identity, chunk partition,
  segment and triangle counts, shared boundaries, collision sliver accounting.
- `course_progress` (172 checks): closed progress, lap length, gate endpoints
  and spacing, equal sectors, centreline anchors with edge clearance and
  backward recovery, start-grid dimensions and on-table slots.
- `course_validation` (23 checks): all eight pure course contracts pass with no
  aggregated findings and the explicit unchecked list.
- `route_features` (34 checks): at least two broad sweepers, at least two
  tight/medium sequences, a flat acceleration straight, at least two width
  transitions, sustained climb and descent, a crest, and the three landmark
  zones.
- `lap_band_estimate` (5 checks): the estimate beats the physical lower bound,
  is ordered, and stays inside a plausible arcade band.
- `overpass_fixture` (22 checks): a bridge span over the aircraft-crossing
  straight; the clear span passes the documented clearance margin, the low
  span is reported as a violation, and the pure validator's overhead contract
  is shown to leave scene overhead obstructions unchecked.
- `blocked_anchor_fixture` (14 checks): a committed reset anchor occupied by a
  proxy car is reported blocked, a laterally clear proxy car passes, and the
  pure validator's reset-anchor contract is shown to leave runtime occupancy
  unchecked.
- `determinism_and_copy_safety` (10 checks): repeated pipeline runs serialize
  identically and returned sample copies cannot rewrite the stored table.

The physical reference-lap stage runs 4 cases and 62 checks:

- `reference_pipeline` (1 check): the committed pipeline builds for the
  physical driver;
- `balanced_starter_mapping` (5 checks): the committed Comet recipe maps to a
  valid motor tuning, adapter envelope and top speed;
- `reference_path_and_profiles` (12 checks): the open road-plane path, the
  closure row, the runoff and both target-speed profiles are valid;
- `reference_lap_measurements` (44 checks): the conservative and aggressive
  flying laps complete with every gate crossed, four sector splits, positive
  edge clearance, zero contacts, a deterministic repeat, and the measured band
  reported against the design aim.

The deliberate failure probe prints `RIVIERA_FAILURE_PROBE` with two checks and
one intentional failure, then exits the distinctive rc 3. A zero exit would
mean failing checks are not detectable.

## Run

From the repository root, using the publisher-pinned engine and the shared
coordinator lock:

```sh
sh tools/riviera_lab/run_validation.sh \
  --project . \
  --godot godot \
  --lock work/agents/coordinator/godot-test.lock \
  --work-root work/riviera_lab \
  --lock-wait 300 --outer-timeout 120 \
  --log work/riviera_lab/validator.log \
  --summary-out work/riviera_lab/summary.json \
  --evidence-out work/riviera_lab/evidence.txt \
  --reference-summary-out work/riviera_lab/reference_lap_summary.json
```

`--godot` and `ROADSTORM_GODOT` override the engine; the runner prefers
`godot` on `PATH` and otherwise falls back to the recorded coordinator
toolchain binary. Without `--source-sha`, the runner freezes the selected
checkout's current committed `HEAD` and overlays only
`content/courses/riviera_run.json` and `tools/riviera_lab/**`, so a normal run
validates the route you actually have. `--source-sha COMMIT` (or
`ROADSTORM_RIVIERA_SOURCE_SHA`) pins an exact historical candidate.

The private stage defaults to the ignored `work/riviera_lab` directory;
`--work-root` must still resolve under the repository's ignored `work/` tree. A
normal run removes its scratch directory and only reports PASS when that
removal verified successfully. `--keep-scratch` preserves the frozen stage,
logs and private cache.

The runner:

- exports a plain frozen `git archive` source tree without mutating Git;
- overlays only the owned route and laboratory paths from the selected
  checkout, and verifies staged overlay hashes match the source overlay;
- records the source SHA, archive SHA-256, per-file overlay SHA-256 values and
  combined overlay-manifest SHA-256 in the evidence;
- uses private `HOME`, `TMPDIR`, `XDG_CACHE_HOME`, `XDG_CONFIG_HOME` and
  `XDG_DATA_HOME` directories and never writes the live checkout's `.godot/`;
- verifies the engine prints the publisher-pinned
  `4.7.2.stable.official.ed1daf0bf` recorded in
  `tools/toolchain/pin/engine.txt`;
- serializes the bounded import/laboratory/reference-lap/probe sequence on the
  shared coordinator lock with `/usr/bin/lockf -k`, closing the lock fd in
  every child and watchdog;
- bounds every engine call with `timeout -k 5`, clamps the outer timeout to
  120 s, stops only the exact recorded child PID if a call times out, and fails
  rather than passing when that happens;
- verifies the summary schema, case counts, per-case passes and zero failed
  checks for both the pure laboratory and the physical reference lap, then
  requires the probe's distinctive rc 3 and `pass:false`;
- removes the scratch directory and verifies the removal before PASS.

## Output contract and exit codes

The laboratory prints one `RIVIERA_LAB_CASE` line per case, then
`RIVIERA_LAB_SUMMARY` and `CHECKS_TOTAL=n CHECKS_FAILED=n`. With
`--summary-out`, the full summary JSON is copied to that path when the
laboratory passes. The physical reference-lap stage prints
`RIVIERA_REFERENCE_LAP_CASE`, `RIVIERA_REFERENCE_LAP_SUMMARY` and the
machine-readable `RIVIERA_REFERENCE_LAP_COHORT`, `RIVIERA_REFERENCE_LAP_BAND`
and `RIVIERA_REFERENCE_LAP_LIMITING` lines. The probe prints
`RIVIERA_FAILURE_PROBE` (`roadstorm.riviera_lab.failure_probe.v1`) and exits 3.

Runner exit codes:

- `0`: import succeeded, both summaries and case gates held with zero failed
  checks, the failure probe exited rc 3 with `pass:false`, and scratch cleanup
  verified (or `--keep-scratch` was given);
- `1`: a validation, summary, probe or cleanup gate failed, or a child had to
  be stopped at the timeout;
- `2`: unsafe arguments, missing tools, an unusable engine, an engine-version
  mismatch, or an archive/overlay failure.

## Regenerating the route

From the repository root:

```sh
python3 tools/riviera_lab/generate_riviera_run.py
```

The generator is deterministic and standard-library-only. It solves the two
closure freedoms (the north sea-view straight length and the tunnel grade) and
writes the committed route document. It is provenance for the authored source,
not a runtime dependency of the laboratory.

## Limits

The pure laboratory evaluates the authored source and the road/progress/
validation contracts. The physical reference lap drives the committed plan-view
centreline and width through the ordinary `DriveLab` motor/gearbox/
`MotorBodyAdapter` integration; the committed adapter integrates a flat support
plane, so route elevation and bank are not physically integrated and grade is
represented in the controller's target-speed profile. The controller consumes
only the committed balanced-starter recipe for car coefficients; the 7.5 and
10.5 m/s^2 lateral values are documented controller assumptions bracketing the
handling fixtures, not read car data. The lap is a measured reference of the
route geometry and motor path, not a full 3D scene, elevation-physics, traffic,
reset or M2.7 acceptance claim. Runtime anchor occupancy and scene overhead
obstructions remain outside the pure `CourseValidator`; the fixture cases prove
the validator reports those limitations and the laboratory reports the fixture
outcome. No M2.5 or milestone acceptance is claimed.

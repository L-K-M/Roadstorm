# Riviera Run graybox route laboratory

This directory is the standalone laboratory for the authored Riviera Run
graybox route. It parses `content/courses/riviera_run.json`
(`roadstorm.road_source.v1`), builds it through the committed
`RoadSourceDocument -> RoadArcSampler -> RoadTransportFrame -> RoadStripBaker`
pipeline, runs `CourseProgress` and `CourseValidator`, measures the route's
road-rhythm features, and reports a deterministic stock reference lap band
estimate. It builds no scene, runs no physics, times no measured reference lap,
and claims neither M2.5 nor milestone acceptance.

## Files

| File | Role |
| --- | --- |
| `content/courses/riviera_run.json` | authored closed graybox route, 18 knots/spans, 3.600 km measured |
| `generate_riviera_run.py` | deterministic standard-library provenance generator for the route |
| `riviera_lab_checks.gd` | source, pipeline, progress, validation, feature and lap-band checks |
| `validate_riviera_lab.gd` | headless `SceneTree` entry point |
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
- the stock reference lap band estimate.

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

The laboratory runs 9 cases and 327 checks in one pinned-engine cohort:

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
- `determinism_and_copy_safety` (10 checks): repeated pipeline runs serialize
  identically and returned sample copies cannot rewrite the stored table.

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
  --evidence-out work/riviera_lab/evidence.txt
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
- serializes the bounded import/laboratory/probe sequence on the shared
  coordinator lock with `/usr/bin/lockf -k`, closing the lock fd in every child
  and watchdog;
- bounds every engine call with `timeout -k 5`, clamps the outer timeout to
  120 s, stops only the exact recorded child PID if a call times out, and fails
  rather than passing when that happens;
- verifies the summary schema, case counts, per-case passes and zero failed
  checks, then requires the probe's distinctive rc 3 and `pass:false`;
- removes the scratch directory and verifies the removal before PASS.

## Output contract and exit codes

The laboratory prints one `RIVIERA_LAB_CASE` line per case, then
`RIVIERA_LAB_SUMMARY` and `CHECKS_TOTAL=n CHECKS_FAILED=n`. With
`--summary-out`, the full summary JSON is copied to that path when the
laboratory passes. The probe prints `RIVIERA_FAILURE_PROBE`
(`roadstorm.riviera_lab.failure_probe.v1`) and exits 3.

Runner exit codes:

- `0`: import succeeded, the summary and case gates held with zero failed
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

This laboratory evaluates the authored source and the pure road/progress/
validation contracts only. Scene integration, collision queries, actual car
motion, runtime anchor occupancy, illegal intersections, scenery in driving
space, barriers, jump landing space, curvature/stopping-distance/bank-and-grade
limits and tagged course-rhythm gates beyond the measurements above are
separate work. The lap band is an estimate, not a measured reference. No M2.5
or milestone acceptance is claimed.

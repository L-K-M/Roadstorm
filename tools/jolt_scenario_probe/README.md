# Jolt scenario placement diagnostic (private, opt-in)

Bounded evidence lab for the M4B `off_line_recovery` logical-placement/Jolt-body
seam. It is **not** a production fix, training authorization, acceptance gate, or
claim of policy/scenario parity. It does not load or hash `JoltTrainingHost`.

## Run

From the selected project root, with the supplied task-private environment:

```sh
tools/jolt_scenario_probe/run_validation.sh --timeout 90 \
  --stage-root ../tmp/jolt-scenario-probe-stage \
  --output-dir ../evidence/jolt_scenario_probe_final
```

Deliberate false-pass control (choose a **new** output directory):

```sh
tools/jolt_scenario_probe/run_validation.sh --timeout 90 \
  --stage-root ../tmp/jolt-scenario-probe-stage \
  --control trust-logical-only \
  --output-dir ../evidence/jolt_scenario_probe_final_negative
```

The positive runner exits 0 only when the validator exits 0 and its complete
summary passes. The negative runner exits **0 as a successful gate test** only
when the validator exits **exactly 1**, emits four real cases, and fails exactly
the four named intended actual-body assertions. Thus the validator's deliberate
failure and the runner's success have different, documented semantics. Any other
validator exit (including 0, 7, timeout, or signal), parse/script/import/load
error, missing/duplicate summary, empty run, or wrong assertion is runner
failure (nonzero). `run.log` retains the underlying validator exit and failures.

The scratch parent must be explicit (`--stage-root` or `ROADSTORM_STAGE_ROOT`),
private to the selected project's task, and outside the source checkout. Output
uses the same containment policy and **must not already exist**; atomic creation
prevents overwriting earlier evidence. `TMPDIR` and all XDG paths must be supplied
and task-private; HOME is inherited, never overridden. Scratch is removed on exit,
including signals. Engine calls are bounded; interruption signals the process
group when it is separately owned, otherwise the timeout process is signaled.

## Source binding and engine

The runner resolves `--project` after argument parsing, freezes that selected
project, and overlays this exact probe directory. It never consults or mutates
Git. `source-sha256.txt` hashes the frozen production, course, fixture, and probe
files actually used; `environment.txt` records the selected project and archive
hash. There is no hard-coded commit or stale candidate-hash claim. No runtime
check proves a commit identity.

Engine output must equal exactly `4.7.2.stable.official.ed1daf0bf` plus one
newline. Extra whitespace and multiple lines are rejected. `test_runner.sh`
exercises malformed-version, expected-negative, and validator-malfunction gates
using a fake engine in private scratch (it is not real physics evidence).

## Method

* Require the production Jolt project setting, production
  `RaceTrainingBridge`/`RaceJoltBackend` scripts, a live Jolt `World3D`, and eight
  real production hulls on CourseSceneBaker static collision.
* Arrange the committed `LearningEvalLab` traffic **after** body setup. Snapshot
  actual body transforms before/after two idle physics frames: logical placement
  must advance no clock and move no body.
* Invoke production `place_on_route` for all eight logical participants, then
  project each actual body origin through production `RaceRouteMotion.project`.
  Compare ego station/lateral to the requested logical route pose with 0.01 m
  tolerances. Off-line cases must reproduce a mismatch and the road hull-center
  clamp; in-corridor cases must match.
* Execute one production 12-tick bridge decision per case. Require successful
  completion, both clocks advancing by 12, backend result at the final tick,
  empty simulation diagnostic, and every actual body moving more than 1 mm.
  The aggregate metric checks all eight actual movement values; a regression
  check rejects a listed body at exactly 1 mm even when all other bodies move.
* Release the lab tree and verify no probe hosts/racers remain.

Positive cases: off-line seed 2202, slower-lead seed 2202, repeated off-line seed
3303, faster-pursuer seed 3303. The repeated off-line case is a determinism
control, not an independent seed sample. No policy is trained or evaluated.

## Geometry limitation (not matching geometry)

The logical bridge uses the committed fixture's **4 m sampled Riviera frames
truncated to an open 1000 m course**. The collision bake uses the **complete
closed Riviera at 2 m sampling**. These are different polygonal approximations,
different station parameterizations, and different extents. They are not claimed
to be identical. The validator interpolates the baked polyline at logical
stations 0, 4, ..., 1000 m and records maximum centerline displacement, heading
difference, width difference, frame counts, and baked length in
`JOLT_SCENARIO_GEOMETRY` and the summary. Matching-scene construction is outside
this diagnostic; production curriculum behavior is unchanged.

## Interpretation

The committed logical off-line recipe requests 0.8 m beyond the **legal
corridor** edge. Production body placement uses a different road hull-center
bound, then a static-safe anchor. Route projection uses sampled chords rather
than the exact authored frame, so sub-millimetric projection offsets are expected.
Only the stated 0.01 m route-coordinate comparison is asserted. The observed
physical shortfall is about 0.3 m, not 0.8 m. This lab does not establish gameplay
consequences, learning impact, or a desired production policy.

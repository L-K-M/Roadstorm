# Race replay laboratory

Pinned-Godot headless checks for `src/race/race_replay.gd`. The laboratory
captures one bounded eight-car `RaceSimulation` run with sparse command
overrides, serializes it, restores it against freshly loaded committed course
and recipe inputs, and requires the final simulation digest and telemetry to
match.

```sh
tools/race_replay_lab/run_validation.sh --timeout 600
```

The runner archives current `HEAD`, overlays only `src/race/race_replay.gd` and
`tools/race_replay_lab/**`, verifies Godot
`4.7.2.stable.official.ed1daf0bf`, imports privately, runs the validator and
requires the deliberate failure probe to exit 3 with one failed check. It uses
private HOME/TMP/XDG directories and the shared engine lock. It does not mutate
Git or use the live `.godot/` cache. `--timeout` bounds each lock/engine stage;
`--stage-root`, `--log` and `--keep-scratch` preserve evidence.

The checks cover:

- source, recipe and resolved MotorTuning identity hashes;
- seed, laps, difficulty, personality and initial-state digest capture;
- byte-identical repeated serialization and JSON round trips;
- canonical ordering of sparse override records;
- restore equality for final digest, results and per-tick telemetry;
- corrupted record hashes, initial hashes, schemas and versions;
- out-of-range, unknown-participant, duplicate-tick, nonfinite and unknown-field
  override refusals;
- serialized-byte, duration and override-count limits;
- source/tuning identity mismatch and caller-input nonmutation.

## Format and bounds

The JSON schema is `roadstorm.race_replay.v2`, version 2. Version 1 records
require their original simulation and replay code. Identity metadata is
plain JSON data and is never treated as a path or command. Restore requires the
caller to supply the committed `CourseProgress.Progress`, resolved
`MotorTuning` objects and expected source/recipe identities. It rebuilds a fresh
simulation and applies the validated overrides through `RaceSimulation.run`.

Limits are 1,048,576 serialized bytes, 4,096 override ticks, 64 commands per
tick, 64 participants and 45,000 logical simulation ticks including countdown. Override ticks must be unique
and inside the captured duration. Commands contain exactly finite normalized
`steer`, `throttle`, `brake` and `handbrake` values. Record content and identity
hashes use SHA-256 over sorted-key, full-precision JSON with integral floats
normalized to integers.

## Limits of the evidence

This is deterministic replay of the committed route-local kinematic
`RaceSimulation`. It is not Jolt contact replay, mid-race physics-state restore,
platform verification, cross-engine determinism evidence or M4 acceptance. The laboratory exercises a short Riviera slice and a seeded race on the full
circuit. Six-course and multi-seed qualification stays in the race matrix.

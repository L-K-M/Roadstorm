# Production race replay capture and restore

Date: 2026-12-03. This is bounded mechanical evidence for the committed
route-local `RaceSimulation`, not M4 acceptance.

## Implementation

`src/race/race_replay.gd` adds `roadstorm.race_replay.v1` version 1. A capture
retains caller-supplied source and per-participant recipe identities, exact
resolved `MotorTuning` identities, the simulation seed/laps/difficulty/
personality, the diagnostic initial state and its digest, sparse per-tick
command overrides, captured logical duration and the expected final
`RaceSimulation` result digest.

Source, recipe, tuning and whole-record hashes are SHA-256 over sorted-key,
full-precision JSON. Integral floats normalize to integers and floats pass
through Godot's JSON text precision boundary before hashing, making in-memory
capture and JSON parse/restore hash identically. Override records are sorted by
tick and participant before serialization.

Restore accepts JSON text or an already parsed dictionary. It validates schema,
version, exact shapes, hashes, finite values, normalized command ranges,
unique ticks, known participants, duration and size before rebuilding. The
caller supplies the committed `CourseProgress.Progress`, resolved
`MotorTuning` objects and expected source/recipe identities. No Godot object is
deserialized and no record field is used as a path or command. A fresh
simulation is rebuilt and run with the validated overrides; the logical
duration, initial state, resolved tuning and final result digest must match.

## Bounds

| Limit | Value |
| --- | ---: |
| Serialized JSON | 1,048,576 bytes |
| Override ticks | 4,096 |
| Commands per override tick | 64 |
| Participants | 64 |
| Total captured logical ticks | 36,000 |
| JSON nesting | 64 |

Each override command contains exactly finite `steer`, `throttle`, `brake` and
`handbrake` values. Steer is in `[-1, 1]`; the other values are in `[0, 1]`.
Duplicate ticks, duplicate participants within a tick, ticks outside the
captured duration and unknown participants are refused.

## Exact command and result

The shared checkout's `HEAD` was
`86babe2a3820a323ec6e923797fa47cface5dd9c`. The runner created a private plain
`git archive` of that commit and overlaid only `src/race/race_replay.gd` and
`tools/race_replay_lab/**`. It used private HOME/TMP/XDG directories and the
shared Godot lock. No Git mutation or live `.godot/` cache was used.

The engine was `/opt/homebrew/bin/godot`, reporting
`Godot Engine v4.7.2.stable.official.ed1daf0bf`.

```sh
tools/race_replay_lab/run_validation.sh --timeout 180 --keep-scratch \
  --stage-root "$PWD/work/agents/611b33e1-31ef-4b9f-901f-68880c1e093e/stage" \
  --log "$PWD/work/agents/611b33e1-31ef-4b9f-901f-68880c1e093e/validator.log"
```

Final result:

```text
CHECKS_TOTAL=38 CHECKS_FAILED=0
RACE_REPLAY_LAB_SUMMARY ... "cases":9,"cases_passed":9,"checks":38,"checks_failed":0 ... "pass":true
failure_probe_rc=3 (expected 3)
scratch=/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/611b33e1-31ef-4b9f-901f-68880c1e093e/stage/race-replay-lab.CH1hfC
race_replay_lab_status=0 source_sha=86babe2a3820a323ec6e923797fa47cface5dd9c timeout=180
```

The nine cases covered committed inputs, capture contract, deterministic
serialization, restore equality, corrupted hashes, schema/version refusal,
override refusals, size/duration limits and identity/atomicity. Restore equality
compared the final digest, results and complete per-tick telemetry. A validly
sealed incorrect final digest was also rejected after replay. The deliberate
failure probe reported one check, one intentional failure, `pass:false` and
exited 3.

`sh -n tools/race_replay_lab/run_validation.sh` passed. Private stage logs are
under the scratch path above; the copied validator log is
`work/agents/611b33e1-31ef-4b9f-901f-68880c1e093e/validator.log`.

## Limits

This replay starts from the diagnostic initial state and reruns the committed
route-local kinematic simulation. It is not Jolt contact replay, mid-race
physics-state restoration, platform verification, cross-engine determinism
evidence or M4/M4.5 acceptance. The laboratory uses one seed, one difficulty and
one bounded eight-car race. It does not replace the seeded race matrix or prove
production deployment behavior.

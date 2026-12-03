# One-car full-Riviera Jolt laboratory

This lab advances one real Jolt `CharacterBody3D` through a complete Riviera lap
using the committed `MotorBodyAdapter`. It is isolated from production
RaceWorld and makes no handling, M1.8, M4.5 or release acceptance claim.

The separate `tools/jolt_eight_car_lab` retains the eight-car real-contact
evidence. An eight-car full-lap variant was attempted first, but the host could
sustain only about 13 logical ticks/s with eight adapter sweeps per tick. That
performance blocker is not treated as solved; this one-car lab provides the
whole-route physics proof without pretending to be eight-car race evidence.

## Run

```sh
sh tools/jolt_full_race_lab/run_validation.sh --timeout 600 \
  --capture work/agents/jolt-full-onecar-capture.json
```

The runner verifies the pinned engine, stages a disposable source tree, uses
private TMPDIR/XDG paths without changing HOME, imports privately, runs the
full-lap and separated negative scenarios twice in fresh worlds, and requires
the invalid-recipe failure probe to refuse before creating a world.

## Recipe

- One canonical 1.8 x 1.0 x 3.8 m hull.
- Real Riviera course collision baked with 1,024-segment chunks to bound
  broadphase work while retaining the authored triangle surface.
- Fixed 60 Hz adapter timestep, batched four logical steps per headless physics
  frame with transform synchronization after every step.
- Lab pure-pursuit controller at a 14 m/s target and 12 m lookahead.
- Explicit frame-table vertical/bank support before each sweep. X/Z, heading,
  motor state and progress remain adapter-owned; support writes no forward
  station. The 0.90 m hull clearance is a laboratory support envelope, not a
  handling calibration.
- Full post-grid lap requires every ordered gate and a valid finish. A 600-tick
  no-progress watchdog fails stalled recipes.
- Fresh-world replay requires identical completion, event and pose digests.

## Output

A passing run prints `JOLT_FULL_SUMMARY` with `"pass":true`, four
`JOLT_FULL_RESULT` rows, `CHECKS_TOTAL=85 CHECKS_FAILED=0`, a passing
`JOLT_FULL_FAILURE_PROBE`, and `[jolt-full-race] PASS`. The optional capture is
bounded to 512 KiB.

## Limits

No production scene, input router, race rules, HUD, camera, audio, save system,
release package or central manifest is modified. The lab does not prove
eight-car full-race performance, mutual-impulse contacts, contact fairness,
cross-platform determinism, human handling, final art or release readiness.

# Eight-car Jolt Riviera integration lab

This is a bounded, isolated real-Jolt integration laboratory. It is not
`RaceWorld`, not a full-race driving result and not M1.8/M4.5 acceptance.

## Run

```sh
sh tools/jolt_eight_car_lab/run_validation.sh --timeout 120
sh tools/jolt_eight_car_lab/run_validation.sh --timeout 120 \
  --capture work/agents/jolt-eight-capture.json
```

The runner verifies the pinned Godot version, stages a disposable source tree,
uses private `TMPDIR` and XDG cache/config/data paths, imports privately and
runs under the shared Godot test lock. It does not use a shared `.godot/` cache
or mutate Git. `--project`, `--godot`, `--lock`, `--stage-dir` and `--timeout`
are available for isolated verification.

## Scope

- One Jolt world with the real Riviera course collision retained.
- Exactly eight `CharacterBody3D` hulls with the canonical 1.8 x 1.0 x 3.8 m
  box shape.
- One existing `MotorBodyAdapter.step()` call per car per fixed 60 Hz tick.
- All tick-start transforms restored before every sweep, so car processing
  order cannot change another participant's collision query.
- Ordinary normalized `DriverCommand` inputs on the straight Riviera start
  span. This lab does not follow the full course.
- Real rear-end contact, physical separation and recontact, plus a separated
  no-contact control.
- Paired events produced by `CarCarImpactProducer` and published to one
  `ImpactEvent.Ledger`.
- Fresh-world replay with exact event, pose and ledger digest equality.
- An opposite sweep-order control with the same event, pose and ledger digests.
- A collision-suppressed failure probe that must publish no events.

The response remains the existing ordered, independent per-body adapter
response. It is not a mutual-impulse resolver.

## Output

A passing run prints `JOLT_EIGHT_SUMMARY` with `"pass":true`, three
`JOLT_EIGHT_RESULT` rows, `CHECKS_TOTAL=13775 CHECKS_FAILED=0`, a passing
`JOLT_EIGHT_FAILURE_PROBE`, and `[jolt-eight] PASS`. The optional capture is
bounded to 1 MiB and contains the three scenario results.

## Limits

No production scene, input router, race rules, HUD, camera, audio, save system,
release package or central asset manifest is modified. The lab does not prove
whole-course completion, route-following AI, four-player split-screen,
cross-platform determinism, gameplay fairness, contact blame, heavy-contact
severity or final handling quality.

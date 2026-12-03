# Jolt adapter profile laboratory

Measurement-only phase profile of the committed `MotorBodyAdapter` Jolt path
on the real Riviera collision. It explains the earlier "eight cars run at about
13 logical ticks/s" observation and gives the race-backend decision two
numbers: the Jolt adapter tick and the existing kinematic `RaceSimulation`
tick. It changes no production source and makes no gameplay, handling, M1, M3.4
or M4 acceptance claim.

## Run

```sh
sh tools/jolt_profile_lab/run_profile.sh \
  --capture work/agents/jolt-profile-capture.json \
  --report work/agents/jolt-profile-report.md
```

The runner freezes tracked source with `git archive HEAD` (or `--sha`),
overlays only this directory, verifies the pinned engine, imports with private
`HOME`/`TMPDIR`/XDG directories, runs `run_profile.gd` and `failure_probe.gd`
under the coordinator Godot lock, and renders the capture with
`summarize_profile.py`. `--lock FILE` substitutes a private lock when the
coordinator lock is held for a long time; timings are then not serialized
against other Godot runs, so record the host load the runner prints. A full run
takes about 7 minutes on the M4 Max, most of it in the per-query variant. `--quick` is a development smoke run (largest
chunk size and the flat control only, all checks applied) and is not evidence.
Results and interpretation: `docs/evidence/jolt-riviera-profile-20261203.md`.

## Matrix

- Worlds: Riviera baked at 2 m sampling with road-strip chunk sizes 32 (the
  baker default), 256 and 1024 (the full-race lab value), plus the committed
  flat HandlingLab bays as the control.
- Spans: `start` (Riviera authored 2x4 grid; HandlingLab straight bay) and
  `bend` (rolling 2x4 pack into `riviera.05_village_tight_left`; HandlingLab
  120 m sweeper).
- Cars: 1 and 8 canonical 1.8 x 1.0 x 3.8 m hulls. With 8 cars on a start span,
  car 2 targets 20 m/s against the pack's 14 m/s and repeatedly rear-ends car 0,
  so real car-car contacts fall inside the measured window.
- Ticks: 30 warmup plus 300 measured, one logical tick per engine physics frame.
- Variants per world, span and car count:
  - `mirror_cached`: instrumented adapter mirror, frame table copied once.
  - `mirror_cached_repeat`: the same in a fresh world (digest repeat).
  - `committed_cached`: the committed `MotorBodyAdapter.step()` (parity and
    unsplit timing).
  - `mirror_per_query` (Riviera only): every projection and pose lookup reads
    `FrameTable.frames`, exactly as `tools/jolt_full_race_lab` does.

## Phases

Per car (microseconds) and per tick (sum over cars, milliseconds):

| Phase | What it times |
| --- | --- |
| `support` | frame-table projection, road pose and support transform write |
| `control` | lab pure-pursuit projection, lookahead pose and command |
| `restore` | synchronized tick-start restore of every body before each sweep, post-step sync and committed-pose install |
| `motor` | adapter input validation and `ArcadeMotor.propose` |
| `sweep_cast` | primary `cast_motion` prediction per substep |
| `sweep_test` | diagnostic `test_move` per substep |
| `commit` | `move_and_collide` per substep and the final body write |
| `yaw_probe` | installed-hull `intersect_shape` probes |
| `adapter_other` | remaining adapter bookkeeping |
| `progress` | post-commit route projection |
| `engine_step` | one `await physics_frame`: the engine's Jolt step, including the broadphase update for moved bodies, plus idle-frame overhead |

`tick_total` is all lab work for the tick plus `engine_step`. The headless
low-processor frame sleep is set to zero inside the lab process so it does not
land in `engine_step`. Broadphase candidate counts (static and car bodies whose
AABB overlaps each car's swept hull AABB) are computed outside the timed
windows. After the 8-car `mirror_cached` start run, each committed query is
timed against one collision group at a time (road chunks, shoulder, terrain,
barrier wall, barrier posts, cars).

## Checks

The run fails when a measurement cannot be trusted: an adapter refusal, a
missing physics frame, a fresh-world digest mismatch, a mirror whose digest
differs from the committed adapter, a per-query run whose digest differs from
the cached run, no contact in an 8-car start run, or a kinematic tick loop whose
digest differs from `RaceSimulation.run()`. Whether a variant meets the 4 ms
p99 budget (docs/BENCHMARKS.md) is reported, not checked. `failure_probe.gd`
must detect tampered recipes and a perturbed run digest.

## Kinematic comparison

`kinematic_profile.gd` builds `RaceSimulation` the way `RaceWorld` does at
this revision (Riviera at 8 m, gates every 80 m, starter recipes, eight
participants) and times every `_step_tick()` through a full race. The planner
drives all eight cars (no human override) and slot 0 uses the sparrow starter
recipe. The kinematic tick includes planner, rules and race state; the Jolt lab
tick does not, so the two numbers are not the same scope.

## Limits

Same-host measurements on a shared, loaded machine; percentiles are noisy at
the tail and are reported per run. No rendering, audio, input, AI planner,
race rules or scenery triggers run in the Jolt matrix. The 0.90 m support
clearance keeps hulls off the road surface on every world. Nothing here
establishes cross-platform performance, handling quality or production
integration.

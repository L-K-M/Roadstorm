# Jolt adapter profile on real Riviera collision

Date: 2026-12-03. Job: wave 1 J06. Scope: measure why eight Jolt cars on the
real Riviera collision ran at about 13 logical ticks/s (about 77 ms per tick)
while the flat bays measured p99 1.48 ms, and give the race-backend decision
(J16) both the Jolt and the kinematic `RaceSimulation` tick cost. Measurement
only: no `src/` change, no gameplay, handling, M1, M3.4, M4 or release claim.

Lab: `tools/jolt_profile_lab/` (README there). Source state: frozen
`git archive` of `41df98e` for the canonical pass and of `d508477` for the
first pass, each with only the lab overlaid. Neither commit range
(`3e3061f..41df98e`) touches the measured paths (`src/simulation`,
`src/course`, `src/race`, `src/laboratory`, `content/courses`,
`tools/jolt_full_race_lab`). Engine `4.7.2.stable.official.ed1daf0bf`,
Jolt Physics, Apple M4 Max (14 logical CPUs), headless, `--fixed-fps 60`.

## Answer

1. **The 77 ms was not Jolt.** It was the laboratory's route support code
   copying the frame table. `RoadTransportFrame.FrameTable.frames` returns
   `_frames.duplicate(true)` (`src/course/road_transport_frame.gd:270`).
   Riviera at 2 m sampling has 1,802 frame dictionaries, and one read of that
   property costs 1,535 to 1,660 us. `tools/jolt_full_race_lab` reads it five
   times per car per tick: `_project` in `_align_ground`, `_steer` and
   `_update_progress`, plus `_road_pose` in `_align_ground` and `_steer`.
   That is about 8 ms per car per tick. With eight cars, `support`, `control`
   and `progress` take 26.6, 26.6 and 13.2 ms of a 67.4 ms p50 tick, which is
   98.6 % of the tick (Riviera chunk 1024, start span, pass 1). The per-query
   variant measures 64.9 to 68.9 ms p50 for eight cars, about 15 ticks/s.
   That is the reported throughput, within the difference in recipe (the
   original also rebuilt the motor tuning on every call and batched four
   ticks per frame).
2. **The Jolt adapter itself is cheap.** With the frame table read once,
   eight cars cost one `MotorBodyAdapter` step each at 41 to 48 us p50 per car.
   Of that, the GDScript `ArcadeMotor` proposal is 24 to 26 us. The Jolt
   queries are 3 to 4 us (`cast_motion`), 2 to 3 us (`test_move`), 1 to 3 us
   (`move_and_collide`) and 3 to 4 us (yaw `intersect_shape`). The
   synchronized transform restore is 4 us per car. The engine step (Jolt step,
   broadphase update and idle frame) is 0.16 to 0.43 ms p50 per tick.
3. **Collision chunk size does not matter.** Chunk sizes 32, 256 and 1024
   change the static body count (61, 12, 6) but not the per-query cost
   (within 1 us). They do not change the trajectories either: pose digests are
   identical across all three chunk sizes for every span and car count. Each
   query sees 4 to 7 broadphase candidates, because the shoulder, terrain,
   barrier wall and barrier-post bodies are whole-course monolithic shapes
   whose AABBs always overlap. Against any single group, a query costs 0.4 to
   1.6 us.
4. **4 ms p99 for eight cars: yes, with cached frame access. Never with
   per-query access.** Across two full passes, the 36 eight-car Riviera runs
   with cached frames (mirror, fresh-world repeat and committed adapter, three
   chunk sizes, two spans) measured tick totals of 0.84 to 1.26 ms p50 and
   1.09 to 4.03 ms p99. The committed `MotorBodyAdapter.step()` variant stayed
   at or below 2.20 ms p99 in all 12 of its runs. One run exceeded 4 ms
   (4.03 ms, chunk 1024 bend, fresh-world repeat). It ran in the second pass
   at host load 16 to 25 on 14 cores, in which a flat-bay control run also
   reached 4.58 ms, so that tail is host contention rather than Riviera
   geometry. All 12 per-query runs exceed the budget (p99 68 to 226 ms).
5. **Kinematic comparison.** The existing kinematic `RaceSimulation` tick for
   eight planner-driven cars on Riviera measures 0.52 ms p50 and 2.32 to
   2.38 ms p99 over a full race of 6,826 running ticks (three unloaded runs).
   Every twelfth tick, all eight planners replan together, and those ticks
   take 2.14 to 2.19 ms p50. A fourth run under host load 25 reached 7.09 ms
   p99. The kinematic tick includes planner, rules and race state but no
   collision; the Jolt lab tick includes collision but no planner, rules or
   race state.

## Method

For each world, span, car count and variant: build a fresh world, place the
cars, run 30 warmup and 300 measured ticks with one logical tick per engine
physics frame, and time every phase with `Time.get_ticks_usec()`. The headless
low-processor frame sleep is set to zero inside the lab process, so it does
not inflate the engine step. Percentiles are nearest rank. Per tick values sum
over all cars; per car values are (tick, car) samples.

- Worlds: Riviera baked at 2 m with strip chunks of 32, 256 and 1024 segments,
  and the committed HandlingLab flat bays as the control.
- Spans: `start` (authored 2x4 grid from rest; with eight cars, car 2 targets
  20 m/s against the pack's 14 m/s and rear-ends car 0 inside the measured
  window) and `bend` (2x4 pack rolling at 10 m/s into
  `riviera.05_village_tight_left`; HandlingLab 120 m sweeper as control).
- Tick structure: the full-race lab's frame-table support and pure-pursuit
  control, the eight-car lab's synchronized tick-start restore before each
  car's sweep, one adapter step per car, then progress projection.
- Variants: `mirror_cached` (instrumented mirror of the committed adapter
  that reuses its static query helpers), `mirror_cached_repeat` (fresh world),
  `committed_cached` (the unmodified `MotorBodyAdapter.step()`) and
  `mirror_per_query` (Riviera only; every lookup reads `FrameTable.frames` as
  the full-race lab does).
- Broadphase: the Jolt step is a world-level phase, so it has per-tick figures
  only (`engine_step`). Per car, the lab counts the static and car bodies
  whose AABB overlaps each swept hull outside the timed windows. After the
  eight-car start run it times each query against one collision group at a
  time.

Canonical command (from the repository root):

```sh
sh tools/jolt_profile_lab/run_profile.sh --stage-dir work/agents/wave1/j06/stage \
  --lock work/agents/wave1/j06/godot-private.lock \
  --capture work/agents/wave1/j06/logs/canonical-capture.json \
  --report work/agents/wave1/j06/logs/canonical-report.md --keep-scratch
```

Outcome: exit 0, `CHECKS_TOTAL=271 CHECKS_FAILED=0`, failure probe passed with
8 of 8 tamperings detected, host load 16.11 before and 24.83 after. The first
pass ran `run_profile.gd` directly on a `d508477` snapshot and reached
`CHECKS_TOTAL=268 CHECKS_FAILED=0` at host load 10.06 before and 11.52 after.
That earlier lab revision had the same timed code paths, but lacked the
contact-tick split and the committed full-race lab timing. A private lock was
used because the coordinator Godot lock was held by another worker's test for
more than 15 minutes, so these timings are not serialized against other
workers' Godot runs.

### Final repeat

The full runner also passed on frozen `ddd2fc2` plus the final lab overlay
(271 checks and all eight failure probes). On that pass, the cached
committed adapter measured 0.89–1.13 ms p50 and 1.02–24.59 ms p99 across
the six eight-car Riviera cases. Both chunk-32 cases exceeded 4 ms in
that pass, with host load 27.82 at start and 17.57 at finish. Across the
eight-car cases, per-query medians were 65.80–83.04 ms. The earlier
low-latency results establish feasibility of the adapter. The loaded
tails remain part of the record and leave the integrated race budget
open.

## Eight-car tick total (ms, p50 / p99; first pass; canonical pass)

| World | Span | mirror_cached | repeat | committed | per_query |
| --- | --- | ---: | ---: | ---: | ---: |
| Riviera chunk 32 | start | 1.01 / 3.94; 0.96 / 1.85 | 0.84 / 1.72; 0.94 / 1.12 | 1.03 / 1.23; 0.96 / 2.20 | 66.75 / 163.00; 64.90 / 74.90 |
| Riviera chunk 32 | bend | 0.97 / 1.09; 1.11 / 1.43 | 1.00 / 1.18; 0.96 / 1.12 | 1.00 / 1.13; 1.02 / 1.40 | 65.41 / 74.13; 66.20 / 81.86 |
| Riviera chunk 256 | start | 1.00 / 1.28; 1.02 / 1.37 | 1.01 / 1.18; 0.96 / 1.27 | 0.98 / 1.14; 0.96 / 1.11 | 66.39 / 134.88; 66.45 / 74.27 |
| Riviera chunk 256 | bend | 1.02 / 1.17; 1.07 / 1.41 | 1.00 / 1.15; 1.05 / 1.28 | 1.01 / 1.16; 1.03 / 1.21 | 65.22 / 68.41; 66.69 / 86.28 |
| Riviera chunk 1024 | start | 0.95 / 1.09; 1.01 / 1.91 | 0.98 / 1.13; 0.96 / 1.90 | 0.96 / 1.15; 0.87 / 1.39 | 67.37 / 75.27; 68.51 / 102.41 |
| Riviera chunk 1024 | bend | 1.03 / 1.24; 1.10 / 2.87 | 1.06 / 1.43; 1.26 / 4.03 | 1.02 / 1.24; 1.03 / 2.04 | 67.54 / 75.22; 68.92 / 225.92 |
| Flat bays | start | 0.92 / 1.14; 1.00 / 2.11 | 0.94 / 1.12; 0.98 / 4.58 | 0.90 / 1.13; 0.98 / 2.37 | n/a |
| Flat bays | bend | 0.95 / 1.13; 0.86 / 2.35 | 0.96 / 1.19; 0.98 / 1.59 | 0.92 / 1.15; 0.85 / 1.17 | n/a |

One-car runs: the 36 cached Riviera runs measure 0.22 to 0.49 ms p50 and 0.47
to 0.88 ms p99, except two canonical-pass tails on chunk 1024 bend (2.01 ms
repeat, 3.59 ms committed). The flat-bay committed start run reached 14.08 ms
p99 during the Jolt stall described below. Per-query one-car ticks are 8.37 to 8.80 ms p50.
One canonical outlier ran at 17.58 ms p50 under load.

## Phase split, eight cars, Riviera chunk 1024 start, first pass (ms per tick, p50 / p95 / p99)

| Phase | cached | per_query |
| --- | ---: | ---: |
| support | 0.08 / 0.09 / 0.09 | 26.63 / 27.97 / 29.67 |
| control | 0.09 / 0.10 / 0.10 | 26.59 / 27.67 / 29.78 |
| restore | 0.03 / 0.04 / 0.04 | 0.04 / 0.04 / 0.05 |
| motor | 0.21 / 0.22 / 0.22 | 0.24 / 0.26 / 0.32 |
| sweep_cast | 0.02 / 0.03 / 0.03 | 0.04 / 0.05 / 0.06 |
| sweep_test | 0.02 / 0.02 / 0.02 | 0.02 / 0.03 / 0.03 |
| commit | 0.01 / 0.01 / 0.02 | 0.01 / 0.02 / 0.02 |
| yaw_probe | 0.03 / 0.03 / 0.03 | 0.03 / 0.04 / 0.05 |
| adapter_other | 0.04 / 0.05 / 0.05 | 0.05 / 0.06 / 0.07 |
| progress | 0.05 / 0.06 / 0.06 | 13.22 / 14.01 / 15.24 |
| engine_step | 0.33 / 0.39 / 0.40 | 0.43 / 0.56 / 0.60 |
| tick_total | 0.95 / 1.05 / 1.09 | 67.37 / 70.25 / 75.27 |

Per car p50 (us), all 12 eight-car Riviera runs, pooled over both passes.
Cached: support 9 to 10, control 11 to 12, restore 4, motor 24 to 26,
sweep_cast 3 to 4, sweep_test 2 to 3, commit 1 to 3, yaw_probe 3 to 4,
adapter_other 5 to 6, progress 6 to 7. Per-query: support 3,182 to 3,311,
control 3,187 to 3,312, progress 1,592 to 1,643, adapter unchanged. The full
per-car p50/p95/p99 tables are in the report.

Contacts: every eight-car start run has 3 contact car-ticks inside the measured
window (wall-like car-car contact through the committed sweep). In the canonical
pass, Riviera contact ticks cost 0.76 to 1.63 ms in the cached variants, no
slower than other ticks. The bend spans produced no contacts and no constrained yaw.

## Query attribution (us per call, eight cars at final poses, canonical pass, chunk 1024)

| Group | cast_motion | test_move | move_and_collide | intersect_shape |
| --- | ---: | ---: | ---: | ---: |
| all (course and cars) | 1.62 | 1.51 | 1.17 | 1.78 |
| road chunks | 1.28 | 0.84 | 0.55 | 1.43 |
| shoulder ribbon (7,204 triangles) | 1.31 | 0.85 | 0.52 | 1.46 |
| terrain ribbon (21,612 triangles) | 1.29 | 0.83 | 0.53 | 1.57 |
| barrier wall (21,612 triangles) | 1.28 | 0.87 | 0.56 | 1.47 |
| barrier posts (1,202 shapes) | 1.30 | 0.89 | 0.58 | 1.45 |
| cars | 1.21 | 0.77 | 0.38 | 1.38 |
| flat bays, all | 1.21 | 0.67 | 0.37 | 1.37 |

## Committed full-race lab, unchanged

`JoltFullRaceLab._step_and_keep()` from `tools/jolt_full_race_lab`, one car,
chunk 1024, 300 measured ticks: step 8.35 / 9.27 / 11.92 ms (p50 / p95 / p99),
engine step 0.35 / 0.50 / 0.59 ms. The lab's one-car per-query variant
reproduces this (8.37 to 8.80 ms p50), and its cached variant runs the same
car at 0.22 to 0.46 ms p50.

## Kinematic RaceSimulation, eight cars on Riviera (us)

Riviera at 8 m (452 frames), gates every 80 m, the three starter recipes,
`RaceWorld` build options, no human override, full race to the finish (all
eight finished, 6,826 running ticks).

| Run | running p50 / p95 / p99 / max | steady (no replan) p50 / p99 | replan ticks p50 / p99 | countdown p50 |
| --- | ---: | ---: | ---: | ---: |
| pass 1, run 1 | 526 / 2,125 / 2,320 / 2,606 | 523 / 711 | 2,162 / 2,525 | 236 |
| pass 1, run 2 | 526 / 2,107 / 2,318 / 3,045 | 524 / 704 | 2,139 / 2,672 | 242 |
| pass 2, run 1 | 525 / 2,152 / 2,379 / 3,888 | 522 / 881 | 2,194 / 3,185 | 238 |
| pass 2, run 2 (load 25) | 521 / 2,569 / 7,092 / 31,196 | 519 / 4,586 | 2,161 / 13,361 | 242 |

The digest `1fc2b7fa63a3c645...` is identical for all four timed simulations
and both reference `RaceSimulation.run()` calls, so the timed loop is the
production tick sequence.

## Determinism

Within every world, span and car-count group, the pose digest from
`mirror_cached` equals the fresh-world repeat and the committed adapter. On
Riviera it also equals the per-query variant. The 60 run digests are also
identical between the two passes, which ran in separate processes on
different source snapshots. Riviera digests are identical across the three
chunk sizes. Same host only; no cross-platform claim.

## Jolt job-system stall (observed once)

The canonical pass logged `WARNING: Jolt Physics job system exceeded the
maximum number of jobs ... Waiting for jobs to become available...` once,
during the flat-bay one-car start run with the committed adapter. In the same
run, the engine step stalled for 123.7, 75.2 and 13.8 ms on three ticks, while
the lab work on those ticks stayed at or below 0.33 ms. Host load was 16 to 25 on
14 CPUs. The warning did not appear in the first pass, the quick run or the
failure probe. This is the warning `docs/STATUS.md` already lists as open. The
new fact is that it coincided with stalls of up to 124 ms, which would break
any frame budget. Cause and frequency remain unestablished.

## Recommendations for J16 and owners

1. A Jolt race backend fits the 4 ms CPU budget for eight cars on Riviera
   if per-tick route code never reads `FrameTable.frames` or any other
   deep-copying getter. Cache one read-only frame array or `CourseProgress`
   samples when the world is built, or add a non-copying indexed accessor in
   `road_transport_frame.gd` (course owner's decision). No current `src/`
   per-tick path reads `FrameTable.frames`; every reader found is build time.
   The risk is in new support and projection code.
2. Do not budget for chunk-size tuning. Pick the strip chunk size for
   streaming and LOD reasons; it does not change query cost or trajectories
   here.
3. Estimated Jolt race tick, not measured: Jolt path about 1.0 ms p50, plus the
   kinematic simulation's planner, rules and state, minus the motor that both
   already include. That gives roughly 1.3 ms p50 and about 3.3 ms on replan
   ticks if tails coincide. Staggering the eight planners across the 12-tick
   cycle (BENCHMARKS already asks this for Roadstormers) would remove the
   2.1 ms replan spike, which is the largest single block in either backend.
4. The tooling labs should cache the frame table: `tools/jolt_full_race_lab`
   (per tick) and `tools/jolt_eight_car_lab` (placement only). An eight-car
   full-lap Jolt replay then becomes practical, at about 1 ms per tick.
5. Investigate the Jolt job-system exhaustion stall under load before any
   play checkpoint relies on frame pacing.

## Limits

- Shared, loaded host; tails vary with other workers' load. p50 values are
  stable to within about 0.3 ms between passes; the p99 values are not.
- 300 measured ticks per run, so a p99 is the third-worst tick.
- The Jolt matrix runs no planner, rules, race state, rendering, audio, input
  or scenery triggers. The kinematic comparison runs no collision. The 0.90 m
  support clearance keeps hulls off the road surface on every world, unlike
  the 0.02 m flat-bay stress lab.
- Contacts are rear-end bumps only (3 car-ticks per eight-car start run). No
  pack-wide or wall-scraping contact load was measured.
- The kinematic comparison uses the committed `race_simulation.gd`. A
  concurrent wave-1 job is editing that file in the live checkout; its fixes
  may change the cost.
- No `src/` file was changed. Every recommendation above is for the owning
  jobs.

## Files

| Path | SHA-256 |
| --- | --- |
| `tools/jolt_profile_lab/README.md` | `c7591f324245960c524a6d9376dc6a5dfdb810231c22332cea8cabcbe56653e8` |
| `tools/jolt_profile_lab/failure_probe.gd` | `3590461e14b0da5796bf17fec362954145c60fc54b3babdc4b34092b2c42c50b` |
| `tools/jolt_profile_lab/jolt_profile_lab.gd` | `aa33d0a4e62c712e992d99513b9a2999925ff065580db38ba91ca9aa5bfa8264` |
| `tools/jolt_profile_lab/kinematic_profile.gd` | `588ab2e6249f79d664fcb8bb0a8719e5fd0adef12f7315f29acbb2b52f0f259c` |
| `tools/jolt_profile_lab/profiled_adapter.gd` | `c55b90fc987cf82876667dc8ab9d3f662a7165ec47222bde3bf2e1c2a624b20f` |
| `tools/jolt_profile_lab/recipe.json` | `6f5183dc469cb016d85f5f8b5faf95d91a003a912d8846658c881007fbb1d564` |
| `tools/jolt_profile_lab/run_profile.gd` | `74712f0eda36ee50ccd02c1fc4697c4c6b214326f855363878f56a26f0179e7c` |
| `tools/jolt_profile_lab/run_profile.sh` | `a13ccaa5447f2f68aeb85d448281899ede0efe1c30e665374354d5ad03770b23` |
| `tools/jolt_profile_lab/summarize_profile.py` | `90f8a8fd075bcb26061c73e8298d35929cb3daf2d21d73f3a8e22207e0d6f5cd` |

The canonical run executed these files. The README changed afterwards (a
documentation edit); its run-time hash was `1f7d9134...`. The captures are
ignored work files: `work/agents/wave1/j06/logs/canonical-capture.json`
(`ad5d0ed93caa6236b0ee2bd66930304a2ee89d5403acbaaa12f2ca4433799cdf`), the
rendered `canonical-report.md`
(`7a23f6bc7afb7e79d2980d506aad2f42581b1261db71951f399b395cba958967`), and the
first pass `full1-capture.json`
(`9b4a9d9e013c04f2f5d0767b1129978eb9c95e8d20d77e330feccfeb532d006a`).

### Runner revisions across passes

The hashes above identify the canonical run on `41df98e`. The final repeat on
`ddd2fc2` and the coordinator quick run on `2b1d73d` used these revisions:

| Pass | `run_profile.gd` SHA-256 | `run_profile.sh` SHA-256 |
| --- | --- | --- |
| Canonical full, `41df98e` | `74712f0eda36ee50ccd02c1fc4697c4c6b214326f855363878f56a26f0179e7c` | `a13ccaa5447f2f68aeb85d448281899ede0efe1c30e665374354d5ad03770b23` |
| Final full, `ddd2fc2` | `efbe0f108f324511567709deeab18ca9c543f3aa76843320fdc8397ad3ad5772` | `a13ccaa5447f2f68aeb85d448281899ede0efe1c30e665374354d5ad03770b23` |
| Coordinator quick, `2b1d73d` | `efbe0f108f324511567709deeab18ca9c543f3aa76843320fdc8397ad3ad5772` | `79b39c2fc8aa44d4fb78f5055a0c69884fb1dd59424b00db24bd4f88955f9a67` |

The integrated shell runner resolves the scratch directory to an absolute path
before assigning Godot's private home and cache paths. The quick invocation
used a relative `--stage-dir`, exited 0, and passed 133 checks and eight probes.
The full measurements retain their own source and runner identities.

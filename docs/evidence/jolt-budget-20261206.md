# Jolt race tick budget closure: adoption record draft (2026-12-06)

Status: draft for the coordinator. The eight-car Jolt race tick is faster with
unchanged traces, but the whole `RaceWorld` tick still exceeds the 4 ms p99
target on the shared host. Jolt is not the default; flipping
`RaceWorld.backend_mode` is reserved for the coordinator.

## Scope and source identity

Work was done in a private plain snapshot of `d85e97e` (`Refuse saves over
uninspected profile bytes`) at `work/agents/jolt-budget/source`. No Git
command mutated anything and nothing was committed. `race_world.gd`,
`main_menu.gd` and `src/save/*` were not edited. Three trees were measured:

| Variant | Contents |
| --- | --- |
| pristine (P) | `d85e97e` plus the budget lab only |
| baseline (B) | pristine plus the profiler hooks, no optimizations |
| candidate (C) | baseline plus the optimizations below |

Godot `4.7.2.stable.official.ed1daf0bf`, headless, `--fixed-fps 60`, private
`TMPDIR` and XDG paths, `HOME` unchanged. The host was shared with other
workers' Godot runs throughout; load figures are recorded per batch.

## Instrumentation

`src/race/race_tick_profiler.gd` (`RaceTickProfiler`) is a development-only
phase timer. `RaceJoltBackend.set_tick_profiler()` attaches it; the backend
forwards it to `RaceMotionTick.set_tick_profiler()` for the first motion
submission only. With no profiler attached, every boundary is one null check
(11 per car plus about 12 per tick, roughly 100 per eight-car tick) and
nothing else runs. Phases are chained laps, so per-tick phase times sum
exactly to the backend step time:

`ranking, capture, support, observation, planner, follower, motor, proposal,
static_plan, pair_resolver, final_plan, body_commit, retry, route_sweep,
commit_state, rules, rule_decisions, state_advance, telemetry`

Timing reads only `Time.get_ticks_usec()` and writes the profiler; profiled
and unprofiled runs of each tree produce the same trace hash (below).

`tools/jolt_budget_lab/jolt_budget_lab.gd` drives the real race scene with
`backend_mode = JOLT`: 181 countdown ticks, then 1,500 running ticks with the
race backend runtime lab's scripted human command, timing every
`RaceWorld.advance_fixed_tick()`. It hashes a per-tick trace (every car's
committed pose, route state, executed command, recovery count, lap and gate,
invalid-world recoveries and ranking) plus a final digest of results, retained
telemetry and initial state. `summarize_budget.py` tabulates its summaries.
The measured tick includes RaceWorld presentation and audio around the backend
step (a median 0.56 ms, see below); the profiler covers the backend step
only.

## Method

Each batch alternates baseline and candidate processes, one process per
1,500-tick race, on Riviera Run (`course.riviera_run`) and Canyon Voltage
(`course.canyon_voltage`): `BCCBBCCB` unprofiled, then `BCCB` and
`BCCBBCCB` profiled, then `PBBPPBBP` on Riviera for the profiler-off cost.
No other Godot process of this job ran during a batch. Reported p99 is the
value at sorted index `ceil(0.99 n) - 1`, the 16th slowest of 1,500 ticks.

## Results

### Whole tick, unprofiled

`RaceWorld.advance_fixed_tick()` in milliseconds, four baseline and four
candidate runs per course, order `BCCBBCCB`. Each cell is the mean over runs
with the run-to-run range.

| Course | Variant | Mean | p50 | p95 | p99 | p99 per run |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| Riviera Run | before (B) | 4.411 (4.332-4.504) | 4.359 (4.282-4.444) | 5.266 (5.164-5.363) | 5.793 (5.621-6.016) | 5.883, 5.651, 5.621, 6.016 |
| Riviera Run | after (C) | 3.593 (3.568-3.615) | 3.572 (3.545-3.606) | 4.201 (4.152-4.254) | 4.626 (4.455-5.087) | 4.484, 4.477, 5.087, 4.455 |
| Canyon Voltage | before (B) | 4.513 (4.359-4.667) | 4.387 (4.225-4.507) | 5.499 (5.258-5.820) | 6.441 (5.827-7.874) | 7.874, 5.827, 5.918, 6.145 |
| Canyon Voltage | after (C) | 3.649 (3.595-3.718) | 3.575 (3.506-3.663) | 4.396 (4.283-4.448) | 4.734 (4.620-4.809) | 4.789, 4.717, 4.809, 4.620 |

Host 1-minute load was 6.1-9.0 (Riviera batch) and 7.5-9.6 (Canyon batch).
On both courses the slowest candidate p99 is below the fastest baseline p99
(5.087 < 5.621 ms on Riviera, 4.809 < 5.827 ms on Canyon), so the p99
improvement (about 1.2 ms on Riviera, 1.7 ms on Canyon by run means, or 1.2 ms
on Canyon without its 7.874 ms baseline outlier) exceeds the run-to-run
spread. The mean tick improved by 0.82 ms (Riviera) and 0.86 ms (Canyon).

### Backend step, profiled

Six baseline and six candidate profiled runs per course (`BCCB` then
`BCCBBCCB`). Three of these 24 runs were disturbed by host stalls while load
rose to 12-23 (single ticks of 101, 126 and 213 ms; two baseline Riviera runs
and one candidate Canyon run). All runs are kept; backend columns and the
phase tables are medians across runs, which those runs do not dominate.

| Course | Variant | Backend mean | Backend p99 | Backend p99, non-replan ticks | Whole-tick p99 per run |
| --- | --- | ---: | ---: | ---: | --- |
| Riviera Run | before | 3.865 | 5.090 | 4.662 | 5.281, 5.530, 5.616, 5.670, 24.992, 39.368 |
| Riviera Run | after | 3.053 | 3.895 | 3.728 | 4.300, 4.393, 4.471, 4.472, 4.606, 4.755 |
| Canyon Voltage | before | 3.676 | 5.014 | 4.445 | 5.469, 5.514, 5.540, 5.547, 6.134, 6.665 |
| Canyon Voltage | after | 2.962 | 3.999 | 3.705 | 4.401, 4.426, 4.476, 4.649, 4.949, 40.698 |

Per-phase backend time on Riviera Run, ms per tick, medians over six runs
each. "Replan-tick mean" is the phase mean over the 135 ticks on which the
5 Hz planners ran.

| Phase | Before mean | After mean | Change | Before p99 | After p99 | Before replan-tick mean | After replan-tick mean |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| route_sweep | 0.461 | 0.295 | -0.166 | 0.603 | 0.378 | 0.461 | 0.294 |
| telemetry | 0.432 | 0.233 | -0.199 | 0.651 | 0.419 | 0.427 | 0.229 |
| support | 0.405 | 0.325 | -0.079 | 0.493 | 0.395 | 0.405 | 0.325 |
| motor | 0.340 | 0.303 | -0.037 | 0.384 | 0.342 | 0.351 | 0.311 |
| observation | 0.276 | 0.218 | -0.058 | 0.325 | 0.265 | 0.280 | 0.220 |
| follower | 0.272 | 0.218 | -0.054 | 0.336 | 0.272 | 0.051 | 0.021 |
| pair_resolver | 0.259 | 0.257 | -0.002 | 0.733 | 0.732 | 0.253 | 0.248 |
| final_plan | 0.247 | 0.240 | -0.008 | 0.334 | 0.315 | 0.251 | 0.239 |
| static_plan | 0.198 | 0.190 | -0.008 | 0.288 | 0.260 | 0.200 | 0.190 |
| capture | 0.184 | 0.159 | -0.025 | 0.357 | 0.284 | 0.192 | 0.163 |
| commit_state | 0.177 | 0.114 | -0.063 | 0.211 | 0.138 | 0.177 | 0.114 |
| rules | 0.164 | 0.158 | -0.006 | 0.228 | 0.196 | 0.166 | 0.159 |
| proposal | 0.123 | 0.068 | -0.055 | 0.150 | 0.083 | 0.129 | 0.070 |
| body_commit | 0.110 | 0.110 | -0.000 | 0.242 | 0.221 | 0.114 | 0.112 |
| planner | 0.094 | 0.060 | -0.035 | 1.174 | 0.765 | 1.048 | 0.661 |
| retry | 0.044 | 0.037 | -0.007 | 1.078 | 0.901 | 0.058 | 0.048 |
| rule_decisions | 0.033 | 0.020 | -0.013 | 0.054 | 0.026 | 0.034 | 0.020 |
| state_advance | 0.024 | 0.023 | -0.001 | 0.033 | 0.029 | 0.024 | 0.023 |
| ranking | 0.021 | 0.021 | -0.000 | 0.028 | 0.028 | 0.021 | 0.021 |
| total | 3.865 | 3.053 | -0.813 | 5.090 | 3.895 | | |

The same table on Canyon Voltage:

| Phase | Before mean | After mean | Change | Before p99 | After p99 | Before replan-tick mean | After replan-tick mean |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| route_sweep | 0.433 | 0.281 | -0.152 | 0.550 | 0.347 | 0.428 | 0.278 |
| support | 0.406 | 0.333 | -0.073 | 0.457 | 0.372 | 0.407 | 0.334 |
| telemetry | 0.357 | 0.178 | -0.179 | 0.546 | 0.354 | 0.360 | 0.177 |
| motor | 0.327 | 0.297 | -0.029 | 0.358 | 0.324 | 0.337 | 0.306 |
| observation | 0.274 | 0.216 | -0.058 | 0.318 | 0.257 | 0.277 | 0.219 |
| pair_resolver | 0.264 | 0.266 | +0.002 | 0.833 | 0.845 | 0.254 | 0.254 |
| follower | 0.263 | 0.214 | -0.049 | 0.322 | 0.261 | 0.051 | 0.022 |
| final_plan | 0.252 | 0.248 | -0.004 | 0.309 | 0.301 | 0.258 | 0.253 |
| static_plan | 0.201 | 0.197 | -0.004 | 0.256 | 0.247 | 0.209 | 0.204 |
| commit_state | 0.175 | 0.112 | -0.062 | 0.193 | 0.129 | 0.174 | 0.112 |
| capture | 0.159 | 0.150 | -0.009 | 0.290 | 0.280 | 0.162 | 0.152 |
| rules | 0.155 | 0.153 | -0.002 | 0.194 | 0.185 | 0.158 | 0.156 |
| proposal | 0.120 | 0.066 | -0.054 | 0.136 | 0.078 | 0.126 | 0.069 |
| body_commit | 0.113 | 0.114 | +0.001 | 0.194 | 0.181 | 0.113 | 0.113 |
| planner | 0.090 | 0.060 | -0.031 | 1.131 | 0.768 | 0.997 | 0.659 |
| rule_decisions | 0.032 | 0.020 | -0.012 | 0.040 | 0.023 | 0.032 | 0.020 |
| state_advance | 0.023 | 0.022 | -0.000 | 0.029 | 0.028 | 0.023 | 0.023 |
| ranking | 0.019 | 0.018 | -0.000 | 0.027 | 0.026 | 0.018 | 0.018 |
| retry | 0.018 | 0.016 | -0.002 | 0.809 | 0.718 | 0.005 | 0.004 |
| total | 3.676 | 2.962 | -0.714 | 5.014 | 3.999 | | |

Before the changes the dominant steady contributors were route sweep,
telemetry (almost entirely the impact feed's per-tick SHA-256 fingerprint),
ground support, motor, observation and follower; the p99 tick was a planner
tick (1.0-1.05 ms of planning concentrated on the tick where all eight cars
replan). Phases left nearly unchanged (pair resolver, static and final plans,
body commit) are dominated by Jolt shape queries and were not targeted.

### Profiler cost when off

Pristine `d85e97e` against the baseline with hooks but no profiler, Riviera,
order `PBBPPBBP`, load 4.6-7.1: pristine p99 5.333, 5.349, 5.229, 5.411
(mean 5.330); baseline p99 5.323, 5.477, 5.233, 5.284 (mean 5.329); identical
trace hashes. No difference is measurable at this noise level, consistent with
about 100 null checks per tick.

## Changes

All changes keep traces bit-identical; none alters a decision, a physics query
or the order of floating-point operations that feed simulation state.

| Change | Files | Target phase | Why it is exact |
| --- | --- | --- | --- |
| Monotonic impact feed: the Jolt backend never resubmits a tick to the feed, so it skips the per-tick SHA-256 fingerprint (about 190 us) kept only to compare same-tick retries. A same-tick resubmission is refused outright. | `race_impact_feed.gd`, `race_jolt_backend.gd` | telemetry | The backend accepts each race tick once, after its retry loop, so the stored fingerprint was never compared. Other feed owners keep the default `FINGERPRINTED` policy. |
| Packed route sample table: one copy of the immutable `CourseProgress` samples into packed arrays, used by `_route_pose_at`, `_frame_at` and `_curvature_at`. | `race_route_samples.gd` (new), `race_simulation.gd` | route_sweep, proposal, observation, commit_state | Each sample field was a script getter. Packed arrays hold the same float64 stations and float32 vectors; arithmetic order is unchanged. |
| Route projection: packed arrays, validation once per sweep, candidate scan over contiguous index ranges in the historical order instead of building and de-duplicating an index array, inline lateral and height terms. | `race_route_motion.gd` | route_sweep | Same candidates in the same order with the same expressions. |
| Ground support: one reused ray query object for the five probes, each probe record built once. | `ground_support_probe.gd` | support, commit_state | Same rays, masks and exclusions; records keep their keys and values. |
| Initial motion plans reused across same-tick resubmissions when body, hull, exact start transform and proposed transform match. | `race_motion_tick.gd`, `race_jolt_backend.gd` | retry | Static geometry does not change within a tick; a changed car is planned again. Reuse is cleared before and after every step. |
| One reused shape query parameter object per motion session; lazy session creation in the probe. | `race_world_physics.gd`, `race_motion_probe.gd` | static_plan, final_plan, pair_resolver | Shape, mask, transform and motion are set on every use; the exclusion list is reset whenever the body changes. |
| Planner: per-planner difficulty and personality profile reuse, safety correction in place for a classic plan (a learned decode still copies), follow path built from samples directly, no deep copies of the plan intent or telemetry in the backend. Planner telemetry now deep-copies its correction records so it shares nothing with the intent. | `classic_planner.gd`, `race_jolt_backend.gd` | planner, follower | Profiles are pure functions of their key. The intent and telemetry records are created per plan and not retained by the planner. |
| Builtin `is_finite()` in hot validation helpers (observation, calibration path, motor, drift phase, support probe). | `classic_planner.gd`, `calibration_driver.gd`, `arcade_motor.gd`, `drift_phase_model.gd`, `ground_support_probe.gd` | planner, follower, motor, support | `is_finite(x)` equals `not is_nan(x) and not is_inf(x)`. |
| Backend bookkeeping: one `owner_simulation()` lookup per step, one route pose for heading plus motor frame, rules decision dictionaries reused from `RaceRules.advance_tick()`, grounded support read once per car. | `race_jolt_backend.gd` | proposal, commit_state, rule_decisions | Same values from the same inputs; the grounded read was hoisted above field writes it does not read. |

## Determinism evidence

- Budget lab, 1,500 running ticks with eight cars: every pristine, baseline
  and candidate run, profiled or not, reported the same trace SHA-256 per
  course. Riviera Run, 28 runs:
  `49d8ce11908cda27af1314cd89e15c4800c1ba9adae2a32a029751277a1a8bfc`.
  Canyon Voltage, 20 runs:
  `316a50fb514d76fb431eff005891224834cb9611eb4cbbff43d5e9cd7638994a`.
  The runs include 3 (Riviera) and 7 (Canyon) invalid-world recoveries.
- Ranking-reuse runtime trace lab
  (`tools/jolt_ranking_reuse_lab/runtime_trace_lab.gd`, 120 ticks, one
  recovery): pristine and candidate trace files are byte-identical, SHA-256
  `9e00cfa1592bc55206c4b6f73c9316639096ecc9fb9d2e7a066fcabaee419071`, final
  digest `fcbac458b0db752153b82cc4ad6dfda20cb8bef6ca53bd34f7f054b07869bf39`.
  That lab's `run_validation.sh` cannot run on `d85e97e` because its
  `overlay.py` anchors no longer match the backend (`overlay anchor 'ranking'
  matched 0 times` on unmodified `d85e97e`); the entry script was run directly.
- Race simulation impact lab output `race-enabled.json` is byte-identical
  (`df64405a2df0221e556202a63f854090ab3ec9287418aade1580eb82fd6c6e10`).
- Summary lines (output paths removed) are identical between pristine and
  candidate for the race start (all seven courses' results digests), seeded
  race (10 seeds), replay, quick race, race world, scenario probe, training
  host, classic planner, calibration driver, calibration path, drift, route
  and route travel delta labs. The full-race and eight-car Jolt lab summaries
  differ only in the `arcade_motor.gd` source hash they report. The cosmetic
  end-to-end lab differs only in engine object instance and collider IDs,
  which are allocation-order handles, not simulation values.

## Validation labs

Entry scripts were run directly on the candidate after a fresh `--import`
(no wrapper that sets `HOME`), each as
`timeout -k 5 <s> env TMPDIR=<tmp> XDG_CACHE_HOME=<cache> XDG_DATA_HOME=<data> XDG_CONFIG_HOME=<config> godot --headless --path <source> --fixed-fps 60 --script res://<entry> [-- args]`.
No log contains `SCRIPT ERROR`, `Parse Error` or an `ERROR:` line.

| Lab entry | Result |
| --- | --- |
| `race_backend_runtime_lab/runtime_lab.gd` | pass, 98 checks; reported 1,500-tick p99 4.692 ms under load (`eight_car_tick_budget_pass: false`) |
| same, `--fail-case=deliberate` | fails as intended, rc 1 |
| `jolt_ranking_reuse_lab/runtime_trace_lab.gd` | ok, 120 ticks, byte-identical to pristine |
| `race_motion_tick_lab/race_motion_tick_lab_entry.gd` | pass, 445 checks |
| `race_motion_tick_lab/heading_reuse_lab_entry.gd` | pass, 410 checks |
| `race_route_lab/route_lab_entry.gd` | pass, 40 checks |
| `support_lab/support_lab_entry.gd` | pass, 885 checks |
| `impact_feed_lab/impact_feed_lab_entry.gd` | pass, 132 checks |
| `impact_feed_lab/race_simulation_impact_lab.gd` | pass, 14 checks |
| `impact_feed_lab/yaw_wall_contact_frame_lab_entry.gd` | pass, 58 checks |
| `jolt_tick_transaction_lab/validate_retry.gd` | pass |
| `jolt_tick_transaction_lab/validate_postcommit.gd` | pass, 56 checks |
| `jolt_tick_transaction_lab/validate_checkpoints.gd` | pass, 44 checks |
| `jolt_recovery_rollback_lab/validate_rollback.gd` | pass, 44 checks |
| `jolt_recovery_hold_lab/validate_hold.gd` | pass, 19 checks |
| `correction_progress_lab` backend, cancel, placement, stall probes | pass, 24, 11, 11 and 3 checks |
| `static_clip_lab/validate_static_clip.gd` | pass, 27 checks |
| `proximity_cache_lab/validate_proximity_cache.gd` | 20 checks, 0 failures |
| `classic_planner_lab/validate_classic_planner_lab.gd` | pass, 522 checks |
| `calibration_driver_lab/validate_calibration_driver_lab.gd` | pass, 402 checks |
| `calibration_path_lab/validate_calibration_path_lab.gd` | pass, 467 checks |
| `drift_lab/validate_drift_lab.gd --case=all` | 321 checks, 0 failed |
| `seeded_race_lab/validate_seeded_race_lab.gd -- --seeds=10` | pass, 86 checks |
| `race_replay_lab/validate_race_replay_lab.gd` | pass, 60 checks |
| `open_grid_route_lab/open_grid_route_lab.gd` | pass, 157 checks |
| `open_grid_lab/open_jolt_validate.gd`, flat and `--banked` | pass, 65 and 67 checks |
| `car_car_resolver_lab/validate_car_car_resolver_lab.gd` | pass, 56,275 checks |
| `jolt_bridge_contact_probe` wall and decision validators | pass, 42 and 255 checks |
| `jolt_bridge_reset_probe/validate_jolt_bridge_reset_probe.gd` | pass, 54 checks |
| `jolt_scenario_probe/validate_jolt_scenario_probe.gd` | pass, 107 checks |
| `jolt_training_host_lab/validate_jolt_training_host.gd` | pass, 96 checks |
| `wall_witness_identity_lab/validate_wall_witness_identity.gd` | pass, 28 checks |
| `cosmetic_envelope_lab` checks and end-to-end | pass, 185 and 117 checks |
| `route_travel_delta_lab/route_travel_delta_lab.gd` | pass, 65 checks |
| `quick_race_lab/quick_race_lab.gd` | pass, 48 checks |
| `race_start_lab/validate_race_start_lab.gd` | 427 checks, 1 failed: Metro Sunset classic AI share finish tick 6093. Identical failure and results digests on unmodified `d85e97e`; pre-existing |
| `road_strip_seam_lab/validate_road_strip_seam_lab.gd` | pass, 130 checks |
| `jolt_full_race_lab/validate_jolt_full_race_lab.gd` | pass, 83 checks |
| `jolt_eight_car_lab/validate_jolt_eight_car_lab.gd` | pass, 13,773 checks |
| `race_world_lab/validate_race_world_lab.gd` | pass, 205 checks |
| `eight_car_stress_lab/validate_eight_car_stress_lab.gd` | pass, 58 checks |
| `drive_lab/validate_drive_lab.gd` | pass, 10,977 checks |
| `ci/scripts/scan_project.gd` | PASS, 0 warnings |

Wrapper-only controls (negative modes of the bridge, reset, training host and
cosmetic runners, and labs' separate failure probes) were not run.

## Remaining gap to 4 ms

The whole-tick p99 is still above 4 ms: 4.455-5.087 ms on Riviera and
4.620-4.809 ms on Canyon unprofiled (run medians 4.48 and 4.75 ms), a gap of
0.46-1.09 ms across those eight runs on this host.
The backend step alone now sits at the target with no margin (median p99
3.90 ms Riviera, 4.00 ms Canyon). The rest of the gap is:

- RaceWorld work outside the backend step: a median 0.56 ms per tick
  (whole-tick mean minus backend mean), unchanged here because
  `race_world.gd` was out of scope.
- Synchronized replanning. Planning runs on 135-136 of the 1,500 ticks: all
  eight planners together on every 12th race tick, plus a few ticks where a
  car has no planner telemetry yet. Planning costs a median 0.66 ms on those
  ticks after this work (1.0-1.05 ms before), and 46-57 of the 75 slowest
  ticks on Riviera and 34-41 on Canyon (undisturbed runs) are replan ticks.
  Without replan ticks the backend p99 is 3.73 ms (Riviera) and 3.70 ms
  (Canyon).
- Contact ticks. The pair resolver's p99 is 0.73-0.85 ms against a 0.26 ms
  mean. In the slowest ticks it is the second largest excess over the mean
  on Riviera and the largest on Canyon.
- Resubmissions. Yaw retries and invalid-world recoveries rerun the motion
  tick; the retry phase p99 is 0.72-0.90 ms on the few ticks where it runs.

These figures come from a shared 14-core host with load between 4.6 and 23;
a quiet reference host may differ in either direction.

## Plan to make Jolt the default

The coordinator owns the flip of `RaceWorld.backend_mode` (currently
`BackendMode.KINEMATIC`). No production path selects Jolt today; only labs do.
Before the flip:

1. Budget. Close the gap above with margin on every current course on the
   reference host, using this lab with interleaved repeats, then measure the
   rendered race scene. The slowest ticks are mostly replan ticks, then
   contact and retry ticks, so the next steps are, in order of expected
   yield:
   - Stagger 5 Hz planning so at most two cars replan per tick. This changes
     traces and AI timing and needs an explicit behavior decision and a
     re-baseline of trace-pinned labs.
   - A no-contact fast path in `CarCarResolver`. An isolated development
     microbenchmark measured about 0.1 ms per solve with no contact, mostly
     participant body construction and end-overlap tests.
   - Cheaper resubmission: re-run only the changed car's final plan when a
     yaw retry or invalid-world recovery touches one car.
   - RaceWorld presentation and audio per-tick work (a median 0.56 ms);
     `race_world.gd` belongs to another worker.
2. Modes that currently refuse Jolt in `race_world.gd`:
   - Time Attack and Arcade Rush require "the kinematic timing path". They
     need Jolt-measured reference times (Arcade Rush references are measured
     per event) or an explicit decision to keep them kinematic.
   - Drift style zones are only resolved for kinematic Quick Race and Career.
     Style scoring must be validated on Jolt route state before those modes
     move.
   - `RaceReplay.capture()` refuses a simulation with a Jolt backend. Replays
     either need a Jolt-capable record or must be disabled for Jolt races.
3. Labs that instantiate the race scene without choosing a backend run
   kinematic today. Each must set `backend_mode` explicitly or be revalidated
   on Jolt, re-baselining any pinned results: `race_world_lab`,
   `race_world_car_lab`, `race_world_course_lab`, `race_world_audio_lab`,
   `career_race_lab`, `local_cup_lab`, `local_exhibition_lab`,
   `local_race_controls_lab`, `guest_result_lab`, `quick_race_progress_lab`,
   `riviera_style_lab`, `arcade_rush_race_lab`, `time_attack_race_lab`,
   `minimap_lab`, `play_check_lab`, `race_entry_lab`, `solo_config_lab`,
   `loadout_lab`, `controller_input_lab`, `menu_save_lab`, `music_lab/scores`
   and the course landmark labs (`alpine_cable_car_lab`,
   `alpine_landmarks_lab`, `canyon_landmarks_lab`, `emerald_landmarks_lab`,
   `metro_landmarks_lab`, `riviera_landmarks_lab`, `stormpeak_landmarks_lab`).
   The landmark labs may only read scene geometry; each must be checked.
4. Labs that already set `backend_mode` explicitly are unaffected by the
   default: `race_backend_runtime_lab`, `jolt_tick_transaction_lab`,
   `jolt_recovery_rollback_lab`, `impact_feed_lab`, `static_clip_lab`,
   `observation_speed_lab`, `cosmetic_envelope_lab`,
   `cosmetic_race_integration_lab`, `cosmetic_terrain_lab` and this lab.
5. Record the flip with the full lab set, the four-player split-screen scene
   and a rendered timing run, then update `docs/STATUS.md`.

## Not done

- The 4 ms whole-tick p99 target is not met; no budget or release claim is
  made.
- Staggered planning, a resolver no-contact fast path, cheaper resubmission
  and RaceWorld presentation work were not implemented. Staggering changes
  traces and needs a behavior decision.
- Only Riviera Run and Canyon Voltage were measured, each for the first
  1,500 running ticks from the grid with one scripted human command. No
  rendered, split-screen or quiet-host measurement was made.
- No independent review of these changes has been obtained.
- New public surface for review: `RaceJoltBackend.set_tick_profiler()`,
  `RaceMotionTick.set_tick_profiler()`,
  `RaceMotionTick.set_initial_plan_reuse()`, and
  `RaceImpactFeed.RetryPolicy` with an optional fourth constructor
  argument whose default keeps the previous behavior.

## Integration and reviews

Applied unchanged to main `ca98b6a` together with the course reshape. On the
combined tree `tools/ci/ci.sh all` passed, and the budget lab on Riviera
reproduced the trace hash `49d8ce11...a8bfc` (whole-tick p99 4.32 ms on a
loaded host). StepFun Step 5 and GLM 5.3 Flash reviewed independently and
found no important issues. Minor follow-ups: phase attribution is approximate
on early motion returns, the lower-level profiler API does not document its
begin/end bracketing, and the `MONOTONIC` retry policy and plan-cache
invalidation have no focused tests yet. Reports:
`review/implementation/jolt-budget-*-20261206.md`.

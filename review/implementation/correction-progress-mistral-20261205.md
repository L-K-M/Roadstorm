# Independent candidate review

Reviewer route: Mistral Large 4 via Pi, provider mistral, model mistral-large-4.

Review complete. I read both candidate files in full, both committed files in full, and all 16 evidence logs. No files were edited and no commands were run.

# Independent read-only review: resume-correction-progress candidate

**Candidate:** `work/agents/resume-correction-progress/source/src/race/race_jolt_backend.gd`, `.../race_route_motion.gd`
**Baseline:** committed `src/race/race_jolt_backend.gd`, `src/race/race_route_motion.gd`
**Evidence:** `work/agents/resume-correction-progress/evidence/*`, `output.log`

## What the candidate changes (confirmed by direct comparison)

The candidate splits two concepts the committed code conflated:

1. **Physical route cursor vs. credited travel.** New `CarBody.projection_station_s` (candidate backend line 45, seeded at 116, maintained at 177, 289, 437, 449) tracks the unwrapped physical projection. `runtime.distance_m` is now credited only by TRAVEL: `next_distance += swept.travel_station_delta_m` (line 450), where the delta is accumulated in `sweep()` only for `MotionKind.TRAVEL` segments (candidate route_motion lines 123, 268, 306-308, published at 347).
2. **Committed behavior credited correction into progress:** `route.sweep(runtime.distance_m, ...)` then `next_distance = swept.projection.station_s` (committed backend lines 423, 435), so any CORRECTION displacement changed committed distance. It also mixed seeds: `project()` used canonical `runtime.station_m` (line 275) while `sweep()` used unwrapped `runtime.distance_m` (line 423). The candidate uses one unwrapped cursor for both (lines 289, 437), which also resolves that latent inconsistency.

## Findings

### F1 (fixed, verified in live-backend probes) — Correction no longer earns progress
- **Committed:** `src/race/race_jolt_backend.gd:423,435`. **Candidate:** `race_jolt_backend.gd:437,449-450`, `race_route_motion.gd:306-307,347`.
- **Repro scenario:** synthetic CORRECTION segment 9 m → 11 m with zero drive. Committed live backend commits `after_distance_m = 5.2` from `before 5.0` and fails 6/15 checks (`evidence/backend-reward-baseline.log`); candidate commits `5.0 → 5.0`, 0/15 failed (`evidence/backend-reward-candidate.log`, `live_jolt_backend: true`). Negative-station case: committed credits `-6.5 → -6.3` (`backend-reproduction.log`), candidate holds (`correction_progress_lab-after.log`).

### F2 (major, untested risk) — Travel-then-correction cancellation within one tick still earns credit
- `race_route_motion.gd:306-308` accumulates each TRAVEL segment's delta independently; there is no net check against the final projection.
- **Scenario:** segments `[TRAVEL 0→2 m, CORRECTION 2→0 m]` in one tick → `travel_station_delta_m = +2` while `projection.station_s` returns to 0. The backend adds +2 to `distance_m` (backend line 450) although the physical cursor is back at the start. Repeated each tick, this is farmable progress. The committed code did not credit this (distance was overwritten by the final projection station).
- **Evidence gap:** `evidence/route_travel_delta_lab-corrected.log` checks "corrections contribute zero" and "mixed sweep preserves travel gate" (55/55 pass) but has no full-cancellation case. Note `route_travel_delta_lab-after.log` is an intermediate build with 3 FAILs (delta 4.0 vs 2.0); the corrected log matches the reviewed source.

### F3 (verified) — Recovery/relocation reanchors at credited progress, not the displaced pose
- Candidate `_recover_invalid_world` (`race_jolt_backend.gd:601-607`) computes `recovery_station = _station_for(progress, runtime.distance_m)`; committed used `runtime.station_m` (line 586). `place_on_route` (candidate 171-178) rebuilds the unwrapped cursor with seam continuity: `continuous_station += roundf((reference - station)/lap_length)*lap_length`.
- Reset path is otherwise unchanged: `_recover` + `place_on_route` + `recovery_hold_ticks = 12` with zero-motion proposals and cleared crossings (`crossings_by_id[id] = []` for recovered cars, ≈line 441), so recovery cannot manufacture a gate crossing or forward gain.
- **Evidence:** `evidence/runtime-after.log` (1500 ticks): `max_recovery_gain_m: 0.0`, 7 invalid-world recoveries, 5 rule recoveries, 54/54 checks pass; `jolt_recovery_hold_lab-corrected.log` 19/19.

### F4 (verified, with one caveat) — Gate crossing and lap transitions
- `sweep()` emits a crossing only for the expected `next_gate_index`, only on a forward TRAVEL segment crossing the gate plane (`from_plane < 0`, `to_plane >= 0`), inside the lateral half-width (`width_m/2 + runoff_m`, or `limits_by_gate_index`) and height band, and only the first crossing per sweep (`race_route_motion.gd:310-344`). Seam handling via `_continuous_gate_station` and the unwrapped cursor works: closed forward/reverse/correction seam checks all pass in `route_travel_delta_lab-corrected.log`.
- **Caveat:** `crossing_time_us` is never populated in production — the backend's `AcceptedSegment.make` calls (backend lines 435-437) pass no times, so every crossing keeps `crossing_time_us = -1` (`race_route_motion.gd:339-341`). Gate timing is purely geometric; the documented "absolute race microseconds" path is untested (and was equally dead in the committed code).

### F5 (evidence-quality caveat) — Controlled probes did not execute the backend
- `controls.log`, `reproduction.log`, and both `route_travel_delta_lab-*.log` report `jolt_backend_executed: false` and `backend_link: "inferred_from_inspected_source_not_physics_verified"`; they drive `RaceRouteMotion.sweep` directly on a synthetic open straight route with no seam control (`output.log` states this explicitly). Live-backend coverage exists only in `backend-reward-candidate.log` / `correction_progress_lab-after.log` (synthetic motion, real backend) and the 1500-tick `runtime-after.log`. So the probe evidence validates `sweep()` in isolation, not the backend's segment mapping under real physics.

### F6 (evidence caveat) — The 1500-tick baseline/candidate divergence is not re-derivable from the evidence
- `evidence/` contains only the candidate 1500-tick run (`runtime-after.log`: 54/54 pass, `human_distance_m: 352.16`, `correction_seen: true`). No 1500-tick baseline log is present. The 120-tick traces do diverge as expected (`runtime-trace-baseline.log` digest `0c3f10a1…` vs `runtime-trace-candidate.log` digest `c43c7b5d…`, 1 invalid-world recovery each), but the magnitude of the 1500-tick difference cannot be independently confirmed from these files.
- Perf note from that run: `eight_car_tick_budget_pass: false` (p99 4.802 ms vs 4.0 ms budget), `performance_claim: false` — the candidate makes no performance claim and currently misses the 8-car tick budget.

### F7 (minor) — Setup seeding skips seam continuity
- Candidate backend line 116 seeds `projection_station_s = runtime.distance_m` directly, unlike `place_on_route` (171-178). Harmless at grid start (small distance) but inconsistent if `setup()` ever runs mid-race on a closed course.

## Bottom line
The core correction (F1) is real and verified against the live backend in the probes; recovery, gate gating, and lap-seam behavior (F3, F4) are sound in the reviewed source and in the 1500-tick candidate run. The material untested risk is F2: per-segment TRAVEL credit lets a same-tick backward correction be overridden by earlier travel, which the committed absolute-projection commit did not allow and no lab case covers.

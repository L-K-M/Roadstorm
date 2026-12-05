# Independent candidate review

Reviewer route: Mistral Large 4 via Pi, provider mistral, model mistral-large-4.

Recheck complete. Read-only; no commands run, no edits. Here is my independent comparison of the four candidate files against `main`, focused on the requested risk areas.

## What actually changed (verified by line-by-line comparison)

**`src/race/race_route_motion.gd`** — only addition is score accounting in `sweep()`: `TickResult` gains `travel_station_delta_m` and `credited_station_delta_m` (candidate lines 122-126). Per segment: TRAVEL adds its signed station delta to both; non-TRAVEL adds `minf(0.0, segment_delta)` to credited only (line 314). Both are published only after the whole sweep succeeds, so a mid-sweep failure publishes nothing (atomicity holds).

**`src/race/race_jolt_backend.gd`** — the real fix. `CarBody` gains `projection_station_s`, the unwrapped *physical* cursor, kept separate from `runtime.distance_m` (credited). `step()` now seeds `route.sweep` from `item.projection_station_s` (line 459) instead of `runtime.distance_m`, commits `next_distance += swept.credited_station_delta_m` (line 469), and advances the physical cursor to `swept.projection.station_s` (line 471). Main committed the physical projection as distance, so corrections moved score.

**`place_on_route()`** (lines 166-201) is new logic: it saves pose/anchor/cursor, places via `_place_initial_or_recovery`, then derives the cursor from the *accepted body* (with fallback to the previous cursor); on projection failure it restores pose and anchor and returns an error without touching runtime progress. On success it clamps `runtime.distance_m = minf(runtime.distance_m, projection.station_s)` so a backward relocation cannot re-earn credited route. `_recover_invalid_world` (line 620) now reanchors at credited progress (`_station_for(progress, runtime.distance_m)`) through `place_on_route` instead of trusting `runtime.station_m` as main did.

**`src/race/race_simulation.gd`** — one change: new `_traffic_distance()` (line ~575) returns `jolt_backend.body_for(id).projection_station_s` under Jolt, else `runtime.distance_m`; `_observation` neighbor gaps use it for both ego and other (main used `distance_m` at line 580). `_proximity_pairs` still uses credited `distance_m`.

**`src/learning/race_training_bridge.gd`** — snapshots gain `physical_distance` when Jolt is attached (`_snapshot_now`, `_ego_snapshot`); new `_traffic_distance()` helper; observation neighbor gap (line ~671), `_note_realized_attempt`, `_surge_window_qualifies`, `_switch_window_qualifies` now use physical distance. Reward paths (`_reward_for_v1`, `reward_for_v2`, `_record_traffic`, `_window_continuous`) are byte-identical to main and still consume credited `distance_m` from telemetry.

## Counterexample check (TRAVEL +0.2 then CORRECTION -0.2 repeated)

- Per pair: credited += +0.2 then += min(0, -0.2) = -0.2 → net 0, so `next_distance` is unchanged each cycle; repeating cannot increase score. Positive correction contributes `min(0, +Δ) = 0` → no reward, and since later TRAVEL deltas are measured from the advanced physical cursor, no double-earn either. Code-wise the invariant holds, and credited ≤ physical displacement in all cases.
- Evidence: `route_travel_delta_lab-antifarm.log` (61/61 PASS, incl. `backward_correction_reduces_credit`, `stationary_following_correction_delta_zero`, partial-failure-publishes-zero) and `backend_probe-antifarm.log` (live Jolt, synthetic: `next_distance_m` 5.0 unchanged while physical station went 5.0→5.2, v1/v2 progress reward 0.0). Note the lab summary says `scoring_executed: false` — the lab verifies the sweep, not full score accumulation.

## Evidence caveats (files that still show FAIL)

- `backend-final-reproduction.log`, `backend-course-reproduction.log`, `backend-reproduction.log` all still FAIL the core "correction does not increase race distance" checks. By naming and content they look like *baseline* reproductions kept for contrast (the candidate's passing counterparts are `backend-final-controls.log`, `backend-course-controls.log`, `correction_progress_lab-after.log`, all pass), but I could not run anything to confirm which is authoritative — flagging explicitly.
- `route_travel_delta_lab-after.log` FAILS 3 travel-delta-sum checks (got 4.0 expected 2.0); the `-corrected` (55/55) and `-antifarm` (61/61) logs pass, so `-after` appears to be a superseded intermediate run. Unverified.

## Remaining unproven cases

1. Multi-cycle TRAVEL/CORRECTION loops at the live Jolt backend level — only single-cycle probes exist; the loop invariant is proven at the `RaceRouteMotion` unit level only.
2. Closed-route seam behavior is proven only in the lab (`closed_*_seam` checks), not with a live backend crossing the lap line with corrections in flight.
3. Recovery-hold + `place_on_route` min() interplay across laps (hold lab passes 19 checks, but not combined with seam crossing).
4. `place_on_route`'s fallback `route.project(previous_cursor, ...)` can accept a body position relative to a stale cursor — designed, but the edge where both projections succeed yet disagree is untested.
5. A refusal inside the post-rules commit loop (`place_on_route` error after earlier cars were already mutated) is tick-level non-atomic — same as main, unchanged, but worth stating.

## Changed behavior to be aware of

- Under Jolt, credited score (`distance_m`, all reward components, clean_pass) no longer moves with correction displacement; physical cursor does. Planner observation gaps and bridge neighbor/surge/switch windows are now *physical*, while `_proximity_pairs`/contact and all reward components remain *credited* — the two channels can now disagree, deliberately, but this is new.
- Non-Jolt kinematic path is behaviorally unchanged (`_traffic_distance` falls back to `distance_m`; the kinematic `_step_tick` never used the sweep deltas).
- `place_on_route` now mutates runtime progress (min-clamp) where main left it untouched — any caller expecting a pure body move will see distance rewind on fallback anchors.

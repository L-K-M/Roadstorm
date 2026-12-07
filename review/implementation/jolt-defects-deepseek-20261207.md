# DeepSeek v4 pro review rounds, Jolt race backend defects (2026-12-07)

## Round 1

## Findings

No important findings.

### Minor

- `src/race/race_route_motion.gd:589` — `_gate_plane()` detects an on-sample gate with exact float equality `_stations[upper] == station`. A gate authored at a sample but carrying a different float64 (e.g. a computed station) would fall through to the interpolation branch (weight ~1) and include an extra chord in `chord_sine`, slightly widening the tolerance. Benign, and the evidence's bit-identical-plane claim covers the six courses.
- `src/race/race_motion_tick.gd:593` — the chained-leg test uses `cursor != session.start_transform` (exact `Transform3D` equality), so a first leg whose cursor is only `is_equal_approx`-equal to the tick-start pose is classed as chained and pays one `_hull_overlaps` call. Harmless: `inside_start_shortfall_m()` returns 0.0 when the hull does not overlap, so no false refusal.
- `tools/ci/labs.list:1087` — the new row's proof regex asserts a specific `JSON.stringify` key order (`"cases"` first). This matches the observed output and mirrors the existing `race_motion_final_reuse` row, but it is fragile against a future key change. Pre-existing convention; CI passed 118 labs.

## Verification

Item 1 (gate planes + station tolerance): `sweep()` still refuses backward/corner/off-width crossings (forward-dot and plane side tests unchanged, `race_route_motion.gd:462-491`); double-count is still blocked by `not result.crossings.is_empty()`. The tolerance `(half_width + vertical_reach)*chord_sine + 1 mm` is a correct geometric bound on how far a cross-section point projects off-station, since `right`/`up` are unit and normal to `forward`. `route.sweep()` has one caller (`race_jolt_backend.gd:751`); the kinematic backend and the ghost/replay modes only touch unchanged `MotionKind` enum constants, so no kinematic path can change (confirmed: all kinematic registry digests identical in `runs/ci/digest-compare.txt`; Metro Sunset seed-1 kinematic digest `2b80e0bf…` equal base/source).

Item 1a: setback is strictly backward (0.5 m steps, 4 steps), closed courses wrap via `fposmod`, `place_on_route()` credits `distance = min(distance, projected)` so progress never advances, and `_install_safe_anchor()` only accepts a pose whose `plan()` returns PLANNED, so placement is never into geometry (`race_jolt_backend.gd:306-317,273`). Test fails 6/16 on base for the stated reason (grid-slot fallback), passes on source.

Item 5: the stuck retry is bounded — each `step()` repeat adds at least one id to `stuck_resets`, and reset cars are marked `recovered`, so a tick makes at most one attempt more than it has active cars; no infinite loop (`race_jolt_backend.gd:381-389`). Rollback is complete: `_restore_tick_cars()` restores body, anchor, cursor, result, station/distance/lateral, recovery/hold counts, drift, command, planner checkpoint, support cache and mask; `restore_tick()` restores rule state; `_restore_prepared_recoveries()` restores the recovery journal; `invalid_world_recoveries`/`last_result` are restored (`race_jolt_backend.gd:394-422,1016-1096`). No RNG exists in the planner or rules, so the rerun is deterministic. Shares the manual-reset zero-motion branch consistently. Test fails 3/19 on base (46.5453 after 46.1519), passes on source.

Item 3: `inside_start_shortfall_m()` restores the collision mask on every path — the only early returns precede the mask write (`race_world_physics.gd:388-396`). It is called only for legs longer than `MAX_COMMIT_DISCREPANCY_M`, so it cannot refuse a leg the commit would accept. `RaceMotionTick` is Jolt-only, so no kinematic cost or behavior change. Lab fails 2/11 on base (refusal absent), passes on source.

Items 2 and 6: correct at the source (`classic_planner.gd:1297` floors at 0; `race_motion_tick.gd:381-384` confirms byte-exact match including hull size). Regression cases fail on base for the stated reason, not missing API: planner 9/536, final_reuse 5/74 (signed-zero + hull width; z-step is a passing control).

Evidence accuracy: route lab 5/61 -> 67; anchor 6/16; stuck 3/19; inside-start 2/11; planner 9/536; final_reuse 5/74. `jolt_budget`/`jolt_budget_profiled` moved only (with per-item attribution); all kinematic consumers identical; `race_motion_inside_start` source-only. Item 7 lab-only claim is supported: pacing probe gives identical Jolt/kinematic traces across fixed/free/jitter, while `cosmetic_race_integration` stays `7b75e0fd…` (124 ticks) vs `b4060ea8…` (131).

VERDICT: PASS

# Open-grid motion review

Reviewer: Mistral Large 4 via `pi-mistral`, 2026-12-05.

Independent motion review before the documented terminal-fall and cache fixes. Base commit: `08ec77a`. The reviewed source was a private candidate export.

Review complete. I read only; no files were edited and no commands were run. All findings below are from static reading of the branch source under `work/agents/resume-open-grid-probe/source/`.

## Confirmed-by-reading defects

**D1. Airborne terminal velocity freezes the fall — `src/race/race_jolt_backend.gd:395-397`**
```gdscript
elif item.support.air_velocity_world_m_s.y > -45.0:
    item.support.air_velocity_world_m_s.y = maxf(-45.0, ... - 18.0 * tick_duration_s)
    displacement.y += item.support.air_velocity_world_m_s.y * tick_duration_s
```
Once `air_velocity_world_m_s.y` reaches the -45.0 clamp (after 2.5 s of continuous air), the `elif` guard is false, so no downward `displacement.y` is ever added again. A car airborne longer than 2.5 s stops falling and hovers at terminal velocity instead of continuing to descend. The clamp-and-apply intent is defeated by the guard condition; the `displacement.y +=` should be outside the `> -45.0` test.

**D2. Stale support cache after recovery can reuse an outdated open-course threshold — `src/race/race_jolt_backend.gd:577-578` (vs. 588-596)**
`_sense` returns `cached_support` whenever `frame == support_transform`, before the open-course branch recomputes `max_support_distance_m` from the current `projection_station_s`. `place_on_route` / `_recover_invalid_world` update `projection_station_s` and can leave the body at `last_safe_transform` (a pose that was previously probed), so the next tick can hit the cache with a threshold computed from the pre-recovery station's road normal. Impact is bounded (the 0.95 m floor and the 0.4 m margin dominate), so I class this as a real but low-severity staleness bug; it is a hypothesis that it is reachable in practice, not exercised by any lab check.

## Hypotheses / edge cases (not defects proven by reading)

**H1. Later bend behind the start tangent is only protected for positive cursors — `src/race/race_route_motion.gd:169`**
The rear-boundary refusal is guarded by `p_previous_station_s < _samples[0].station_s`, so it applies while the cursor is still on the negative grid. If a later open-course bend physically passes behind the start tangent near the grid, a grid car (negative cursor) at that bend would have `signed_station < 0` and be refused by lines 173-179 even though the position is on the authored course. The lab case `_case_open_bend_behind_start_tangent` only exercises a positive cursor (3.8), so this exact interaction is untested. This may be intentional (grid cars should not be near the hairpin), but it is not covered.

**H2. Virtual grid segment is reachable from a positive cursor — `src/race/race_route_motion.gd:241, 446-452`**
`_prestart_segment_in_search` only requires window overlap with `[prestart_min, 0]`, so a car at a small positive station can project onto the virtual segment if within `search_radius_m`. This is branch-continuous behavior and crossings still require forward TRAVEL, so I do not consider it a defect, but it means negative stations are not exclusively a grid-cursor phenomenon.

## Areas checked and found correct (observations)

- **Negative-grid search**: `_cache_open_prestart_segment` (lines 423-443) builds the virtual segment from `min(slot station) - OPEN_GRID_REAR_MARGIN_M` to sample 0; the virtual candidate (lines 241-271) correctly refuses to clamp points outside `[0,1]` on the chord (`raw_fraction` gate at line 252), and the rear bound plus local-search checks (169-179) match the lab's refusal expectations. The `sample_index == -1` marker and `_frame_at(-1, ...)` fallback to the first frame are consistent.
- **Start-line crossing**: `sweep` lines 374-404 require a forward TRAVEL segment, plane sign change (`from_plane < 0 <= to_plane`), gate station inside the projected segment span, and forward projected motion. Gate 0 at station 0 on an open course is handled by `_continuous_gate_station` returning `gate.station_s` unwrapped. The lab's grid-to-route sweep (delta 6.0, one crossing at station 0) is consistent with this logic.
- **Credit vs projection**: `travel_station_delta_m` vs `credited_station_delta_m` (lines 362-367) implement exactly the documented rule (TRAVEL earns signed delta; corrections only offset backward, never earn forward). The intentional divergence between the physical cursor `projection_station_s` and credited `distance_m` is documented on `CarBody` and in the lab comment about graded projection.
- **Support threshold / footprint clearance**: `max_support_distance_m = maxf(0.95, 0.5*size.y + GROUND_CLEARANCE_M + rise + 0.4)` (lines 595-596) is consistent with `SupportProbe` semantics (distance from hull origin along local down, `ground_support_probe.gd:27-29, 401`). The +0.6 m airborne lab check is correctly airborne because 0.6 > the 0.4 margin; placement at line 231 adds the same `_planar_footprint_rise` (clamped to 0.8 open / 0.36 closed, lines 27-29, 616), so rest distance sits 0.4 m under the threshold on both flat and banked grades. `normal.y <= 0` guard in `_planar_footprint_rise` (line 612) protects the division.
- **Unsafe static geometry**: `_install_safe_anchor` (lines 234-240) requires a full `WorldPhysics.Session.plan` to be PLANNED at the candidate pose, with fallback to `last_safe_transform`; placement rays are static-mask-only. Lab checks that support collider meta is `Road/OpenGridApproach`.
- **Tools**: `run_open_grid_lab.sh` correctly pins the Godot version and SHA-256, isolates a scratch copy, and requires exactly one passing summary per lab. Note it also runs `tools/open_grid_geometry_lab/validate_open_grid_geometry_lab.gd`, which is outside the reviewed set. `open_grid_probe.gd`/`open_jolt_probe.gd` are thin observation wrappers; `open_jolt_validate.gd` checks (negative start station, unmodified credited progress, spacing, airborne gap, 120+ ticks, zero invalid-world recoveries) align with the implementation.

## Minor observations

- `setup()` sets `footprint_inset_fraction = 0.0` (race_jolt_backend.gd:141), placing footprint probes exactly on the hull edges; the probe docs suggest 0.15 keeps them inside. Low risk.
- `Config.is_valid` hard-codes the 4 m segment envelope (`max_segment_length_m <= 4.0 + EPSILON`, race_route_motion.gd:55-56); consistent with the sweep error message but a hidden coupling.
- Nothing in the reviewed code was executed; all "pass" expectations above are read-through consistency checks, not test runs.

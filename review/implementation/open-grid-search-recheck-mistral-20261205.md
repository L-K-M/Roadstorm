# Open-grid local search recheck

Reviewer: Mistral Large 4 via `pi-mistral`, 2026-12-05. Static review of the v4 private candidate, base `08ec77a`. The positive-cursor permissive-distance control was added after this review and failed before the guard and passed after it. The earlier hairpin check targets the separate prestart early-refusal defect and was observed failing before that fix.

Read-only recheck complete. Files reviewed (identical in the worktree `source/` copy and the `results/` snapshot, and matching the main checkout):

- `work/agents/resume-open-grid-integration-v4/source/src/race/race_route_motion.gd`
- `work/agents/resume-open-grid-integration-v4/source/tools/open_grid_route_lab/open_grid_route_lab.gd`

## Verdict

The `station_delta` guard at `race_route_motion.gd:260` (`station_delta <= _config.search_radius_m + EPSILON`) does fix the reported bug and does not break seam traversal, negative-grid behavior, closed-route parity, or real-hairpin selection. Two minor test-strength gaps, no code defects found.

## Why the fix works

The bug: for a positive previous cursor (e.g. +0.5), the early rear-boundary check at lines 169-180 is skipped (it only runs when `p_previous_station_s < _samples[0].station_s`), while `_prestart_segment_in_search(minimum, maximum)` at lines 448-454 is pure window overlap — window [-3.5, 4.5] overlaps the virtual grid segment [~ -10, 0]. So a far grid point (station -5.5) whose raw fraction is inside [0,1] (line 252) could win on distance alone, jumping the cursor from +0.5 to -5.5. The guard at line 260 rejects any virtual-segment candidate whose station is more than `search_radius_m` from the cursor, making the virtual segment consistent with the ordinary-segment window check at lines 209-213, which already bounds ordinary projections to the same ±`search_radius_m` window.

## Assessed behaviors

- **Valid seam traversal**: each grid→route hop in the sweep test has per-projection delta ≤ 4 m (e.g. -5.5 → -3.5 → -0.5 → +0.5), so the guard never rejects a legitimate crossing; backward moves within radius (cursor 0.5 → station -0.5, delta 1.0) remain allowed, matching ordinary-segment behavior. Lab: `_case_start_line_transition` (sweep from -5.5 to +0.5, one gate crossing at station 0).
- **Negative-grid behavior**: negative cursors keep small deltas and pass; covered by `grid_slot_*_projects` / `grid_slot_*_stays_negative` / `grid_slot_*_uses_virtual_segment` and `virtual_segment_keeps_closest_point_projection` (lab line 194). The negative-cursor rear boundary is enforced earlier at lines 173-180, unchanged.
- **Closed-route parity**: `_cache_open_prestart_segment` returns early when `_closed` (line 426), so `_prestart_min_station_s` stays NAN and `_prestart_segment_in_search` returns false (line 449) — the guarded block is unreachable on closed routes. Parity test `_case_closed_parity` covers negative station near the seam.
- **Real hairpins**: for a positive cursor, a later bend behind the start tangent (synthetic hairpin test, lab line 218) is no longer shadowed by the virtual segment, because the virtual candidate (station ~ -1, delta ~4.9 > 4) is rejected by the guard while the hairpin wins on distance. The early check correctly skips positive cursors (lines 166-168 comment), so the guard is the operative protection here.

## Flagged issues (minor, test coverage only)

1. **Lab line 181** (`positive_cursor_cannot_jump_to_distant_virtual_grid`): with the default config (`max_projection_distance_m = 3.0`), the refusal of `project(0.5, far_inside_grid)` could come from the distance clamp at `race_route_motion.gd:285` rather than the new guard, since the real-segment candidate is 5.5 m away. The permissive-config check that isolates refusal from the distance clamp (lab line 171, `bounded_grid_refusal_does_not_depend_on_distance_clamp`) uses cursor -2.5, which exits via the early rear-boundary path at lines 173-176 and never reaches the guard. There is no permissive-`max_projection_distance_m` test with a positive cursor and a distant virtual-grid point, so the guard itself is not isolated by a regression check.
2. **Lab line 218** (`later_open_bend_behind_start_tangent_projects`): the virtual candidate for the hairpin point has distance ~1.0 vs. the hairpin's ~0.0, so the hairpin wins on distance even without the guard; this test would pass on the pre-fix code and does not exercise guard-vs-hairpin shadowing.

No changes made, no commands run.

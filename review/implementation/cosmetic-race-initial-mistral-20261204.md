# Cosmetic race integration review

Reviewer: Mistral Vibe `mistral-large-4-0-3`

Review complete. I verified the patch hash, applied it to a scratch archive of `9f709f2`, byte-compared all four files against `source/`, read the integration and its dependencies end to end, and inspected the claimed run logs. No edits, agents, or Git mutations were made (the scratch archive lives in `/tmp/rs-review-base`).

## Verdict: one concrete high-impact defect; otherwise sound, with minor observations

### Defect 1 (high): impact-routing tick comparison is off by one — real Jolt impacts are never consumed

`source/src/presentation/race_world.gd:1512-1517`:

```gdscript
var tick := simulation.state.race_ticks
...
if event == null or not event.is_committed() or event.tick_index != tick:
    _cosmetic_impact_events_rejected += 1
```

Production events are **not** stamped with the post-step `state.race_ticks`. In `source/src/race/race_jolt_backend.gd`, `step()` calls `motion.tick(proposals, owner_simulation().state.race_ticks, probe)` at lines 340/373, then `state.advance_tick(tick_inputs)` at line 457, which does `_race_ticks += 1` (`source/src/race/race_state.gd:902`), and only then `last_impact_report = impact_feed.accept(last_result, false)` at line 462. Feed events carry `tick_index = last_result.tick_index` (the pre-increment value, see `race_impact_feed.gd:219` and `impact_event` builder), so at consume time every real event has `tick_index == race_ticks - 1` and fails the `!= tick` check. The correct comparison target is `backend.last_result.tick_index`.

**Corroborating evidence in the patch's own logs**: `source/work/cosmetic_race_integration_lab/run.87Izwc/enabled.json` reports `events_consumed: 0, events_rejected: 12` for the 124-tick live drive — 12 real feed events were published during actual racing and all 12 were rejected. The lab masks the defect because its fixtures are stamped with the post-step value: `validate_cosmetic_race_integration.gd:213` (`var tick := world.simulation.state.race_ticks`) and `:409`, which is exactly the value the buggy check compares against.

**Impact**: in a live race the opt-in cosmetic integration never routes a real impact (no fragments, no part damage); it only inflates `events_rejected`. No crash, no simulation mutation — the enabled/disabled trace identity still holds — but the feature's core path is dead outside synthetic fixtures. The dedup key `_cosmetic_impact_tick` (race_world.gd:1513) uses the same post-step value and should key on `last_result.tick_index` alongside any fix.

### Minor observations (low impact)

- `race_world.gd:1505-1510`: when `last_result` is not committed, `report.published.size()` is counted as rejected without marking IDs; repeated delivery of that report would double-count. Mostly defensive (`accept` nulls the report for non-committed results), so rarely reachable.
- `_reset_cosmetic_attempt_state` (race_world.gd:1444-1452) does not reset the cumulative `events_consumed/rejected`, `recovery_resets`, `visibility_updates/failures` counters — `cosmetic_development_report()` is cumulative across attempts. Diagnostic-only.
- Null-vs-valid inconsistency: `_refresh_cosmetic_event_view`/`_sync_cosmetic_event_poses`/`_consume_committed_cosmetic_impacts`/`_update_cosmetic_visibility` use plain `== null`, while `_sync_cosmetic_damage_transforms`/`_ensure`/`_teardown` use `is_instance_valid`. Not reachable today since only `RaceWorld` frees the controller and nulls the reference.
- `debris_global_bounds` (cosmetic_damage_controller.gd:343) skips invalid nodes; a freed node with a live record would make the batch incomplete and `update_debris_visibility` rejects fail-closed ("incomplete_visibility_batch"). Safe as written.
- Runner safety deviation: `run_validation.sh` runs `--headless --path "$PROJECT" --import` and the validation directly against the project root, writing `$PROJECT/.godot/` (gitignored), instead of a staged scratch copy like `tools/cosmetic_damage_visual_lab/run_validation.sh` does with `$run_dir/stage`. AGENTS.md directs isolated snapshots during the implementation run (satisfied when run from `source/`, as REPORT describes; post-merge, a run from the main checkout would import into the shared `.godot`). Run dirs under `$PROJECT/work/` are also retained. The safety-positive parts are solid: pinned-version check, `timeout -k 5` bounds, TMPDIR/XDG isolation, engine-error/ObjectDB-leak grep on all four logs, and a failure control that must exit non-zero with `pass:false`.

### Areas verified clean

- **Patch integrity**: SHA-256 matches `568d2302…`; applies cleanly to `9f709f2`; all four files byte-match `source/` (independent `git archive` + `git apply` + `cmp`).
- **Provenance/duplicate/refusal**: committed, non-rolled-back, `COMMITTED`-status gate on `last_result`; per-event `is_committed()`, ledger `find_by_id` + `same_payload` comparison, per-tick `event_id` dedup; the rogue uncommitted non-ledger event is rejected and a repeated report does not double-consume (tested in `_multiple_same_frame_events_case`).
- **Interpolation/camera timing**: pre-event visibility sampled after interpolated poses and a zero-delta camera update (`_refresh_cosmetic_event_view`, race_world.gd:1474); car nodes snapped to committed `_current_poses` before consumption so fragments spawn from committed poses (`_sync_binding` uses `intact_visual.global_transform`); post-event resample in `_advance_cosmetic_damage` (1613) before `advance_visuals`, which refuses to advance without a current visibility frame (controller :302-306). Visibility batches are fully validated (1..`MAX_CAMERA_VIEWS`=4, complete serial coverage, bool arrays) with conservative "visible" fallbacks for invalid cameras/non-finite bounds.
- **Pause**: `advance_fixed_tick` and `_advance_cosmetic_damage` both gate on `paused`; the pause test asserts frozen ages/transforms and exactly +0.25 s after resume.
- **Recovery/grid/teardown**: recovery resets only the car whose committed `recovery_count` rose, debris preserved; `_begin_attempt` → `_reset_cosmetic_attempt_state` repairs parts but keeps debris on grid restart; `_exit_tree` tears down the controller before the backend; controller `teardown()` removes assemblies and the debris root; configure failures fail closed with an explicit `_cosmetic_damage_error`.
- **Invalid input / missing dependency**: kinematic-mode run records "requires the Jolt impact feed", creates no controller, and does not fail race ticks; `update_debris_visibility(0, {})` marks debris invalid; `advance_visuals` guards non-finite/<=0 delta; lab fixtures are null-guarded (the coordinator-noted null-world script errors are fixed in this revision).
- **Asset mapping**: `_cosmetic_asset_id_for` (race_world.gd:1396) maps only the three starter recipes (`sparrow`/`comet`/`slidewinder` and full `car.*` ids); reward cars map to `""` and are skipped; manifest exists at `assets/cars/cosmetic_prep/manifest.json`.
- **Enabled/disabled trace tests**: runner asserts `enabled["trace"] == disabled["trace"]` and active flags; both logs show the identical digest `fd9a91bf…`, and the disabled case asserts no controller node, assemblies, or debris roots. All four logs show zero engine errors/leaks; failure control exited non-zero with `pass:false` (observed in `failure-control.json`).

### Limits of this review

Static, read-only analysis: I inspected the claimed logs and summaries on disk but did not re-run Godot or the suite in this environment. The off-by-one conclusion rests on code ordering (`race_jolt_backend.gd:340/373 → 457 → 462`, `race_state.gd:902`) plus the `rejected: 12 / consumed: 0` counters in the enabled run's own report; a live instrumented run comparing `last_result.tick_index` to `state.race_ticks` would confirm it directly.

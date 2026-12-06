# Independent review: J24 jolt-budget (fix.diff, base d85e97e)

Read-only review of `work/agents/jolt-budget/fix.diff` against `pristine/` (d85e97e),
patched tree in `source/`, logs in `logs/`. No files modified, no Godot runs, no network,
no subagents. Citations are `file:line` in the patched tree.

## Verdict

No important findings: no change alters simulation results, determinism, or persisted
state, and the worker's trace-identity claims are corroborated by the logs. Findings are minor.

## What I verified

1. **MONOTONIC impact feed** (`race_impact_feed.gd:31-37,81-83,474-479`). The only
   production constructor is `race_jolt_backend.gd:173`; the FINGERPRINTED default is
   preserved for all other owners. `accept()` runs exactly once per committed tick, as the
   last statement of a fully successful step (`race_jolt_backend.gd:786-789`), after
   `state.advance_tick` has advanced the clock. A refused step never reaches `accept()`, so
   a same-tick second accept is unreachable today. If it ever happened, MONOTONIC fails
   closed (refuse), so a changed impact set can only be *dropped*, never wrongly accepted;
   consumers (`race_world.gd:1533-1556`, `race_training_bridge.gd:490-500`) treat a
   refused/null report as "no events", so even that degrades to lost cosmetic or training
   attribution, not wrong physics. `_refuse()` does not touch `_last_tick`
   (`race_impact_feed.gd:752-756`), so a refusal cannot poison a later accept. `reset()`
   clears all feed state and the countdown step calls it — no cross-session leak.
2. **Initial-plan reuse** (`race_motion_tick.gd:347-367`, `race_jolt_backend.gd:349-352,540-543`).
   Enabled only inside one `_step_running`, disabled unconditionally after it, cache cleared
   on every transition (`race_motion_tick.gd:190-192`). The key (body, hull, exact start and
   proposed transforms) fully determines the static plan; yaw retry changes the failed car's
   transform and invalid-world recovery moves the body (`race_jolt_backend.gd:1023-1041`),
   so both replan. The cached `Plan` is never mutated after planning: `Session.plan()` builds
   a fresh one-shot Plan (`race_world_physics.gd:166-230`) and `_plan_final_phases` only
   reads `initial_plan` (`race_motion_tick.gd:400-467`).
3. **Removed deep copies** (`classic_planner.gd:757-764`, `race_jolt_backend.gd:462-466`).
   `ordinary_intent` is read only in the learned branch, where it still holds the
   pre-correction record. Retained telemetry reads scalars out of the intent and deep-copies
   the one shared structure, `corrections` (`classic_planner.gd:1596-1597,1240-1247`). The
   kinematic path keeps its `duplicate(true)` (`race_simulation.gd:463`). Rollback journals
   stored references before and after (`race_jolt_backend.gd:927-928,968-969`); no downstream
   mutation of `item.intent` or telemetry exists.
4. **Cached profiles** (`classic_planner.gd:598-613,664-665,686-687`). Both profile classes
   are pure value objects built from static const tables (`classic_planner.gd:125-201`,
   `classic_calibration.gd:1009-1046`); nothing else writes their fields. Per-planner caching
   keyed on label/int is exact; `reset()` need not clear them.
5. **Packed route tables.** `CourseProgress.Progress` is immutable after `make()`
   (`course_progress.gd:930-954`), so `_samples()` keyed on object identity
   (`race_simulation.gd:709-712`) cannot go stale. `floor_index` replicates the historical
   upper-biased search (`race_route_samples.gd:49-61`), `_table_lookup_station` matches
   `_lookup_station` (`race_simulation.gd:714-717` vs `pristine/...:699-702`). Packed arrays
   store the same float64/float32 values; expressions are unchanged. The projection scan
   emits the same candidates in the same order (window, low tail, high tail, deduplicated
   against earlier ranges), preserving tie behavior. RouteMotion's tables are built once in
   `_init` and the class is immutable; `sweep()` checks `_input_valid()`, which includes
   the two-sample minimum (`race_route_motion.gd:379-382,479-487`).
6. **Reused query objects.** `_static_query` re-sets shape, mask, transform, motion and the
   exclusion list on every use (`race_world_physics.gd:510-533`); `_hull_overlaps` passes
   zero motion, matching the fresh-object default. The support probe re-sets `from`/`to` per
   ray, its other fields are constant across rays (`ground_support_probe.gd:337-356`). Lazy
   probe sessions equal eager ones because bodies cannot move between `configure()` and the
   resolver's queries (`race_motion_probe.gd:18-47`).
7. **Backend hoists.** `_route_frame` computes exactly `_route_heading` + `_frame_at_station`
   from one pose (`race_jolt_backend.gd:1087-1092` vs `1043-1046,1082-1085`) at a station
   nothing in the proposal loop writes. The hoisted `grounded` read touches only the body and
   support cache (`:856-857`), not the `runtime.car` fields written between old and new call
   sites. `decision_dicts` is built fresh per `advance_tick` and not retained by RaceRules
   (`race_rules.gd:523,540,559`); the `get(...,{})` fallback is safe.
8. **`is_finite` swaps.** `is_finite(x)` equals `not is_nan(x) and not is_inf(x)`; all swaps
   are mechanical, `_positive_finite_or_inf` keeps its inf branch (`arcade_motor.gd:436-440`).
   The direct `CalibrationPath` construction bypasses no outcome-relevant validation:
   `from_arrays` checks only types/sizes, `PathSample.make` is a plain constructor, and
   `validation_error()` re-checks contents per use (`calibration_driver.gd:128-217`).
9. **Profiler inertness.** Every `lap`/`note_replan` call site is null-guarded; the only
   unconditional additions per tick are one empty-dictionary clear and the merged route-pose
   lookup. Empirically: pristine-vs-baseline PBBPPBBP runs show identical trace hashes and
   equal p99 means, 5.330 vs 5.329 ms (`logs/r2-pb/*.log`).

## Evidence spot-check

- Riviera unprofiled B/C: p99 5.883/5.651/5.621/6.016 (B) and 4.484/4.477/5.087/4.455 (C),
  all trace `49d8ce11908c...` (`logs/r1-riviera/`) — matches the draft exactly; same for
  Canyon (`r1-canyon/`, trace `316a50fb514d...`), the profiled batches (`r1p-`,`r2p-riviera/`),
  and the disclosed 24.99/39.37 ms disturbed baseline runs. The three archived
  `logs/trace-*.jsonl` files are byte-identical (`diff -q`).
- `labs-final/runtime.log`: p99_ms 4.692, 98 checks, `eight_car_tick_budget_pass: false` —
  the budget miss is reported honestly. `labs-final*/race_start.log`: identical results
  digests, same single pre-existing failure on both trees. `scan.log`: PASS.
- Caveat: python3 execution was denied by the sandbox, so I tabulated logs with grep rather
  than running `summarize_budget.py`; figures come from raw summary lines. The
  seven-course/ten-seed "identical summaries" claim was checked only for race start.
## Minor findings

- `race_route_motion.gd:156-165` — a null entry in `progress_samples` used to be a hard
  runtime error; it now silently becomes NaN stations / zero chords / zero frames and yields
  garbage projections. Unreachable via `Progress.make`, but the failure went loud to silent.
- `race_motion_tick.gd:182-192` — `set_initial_plan_reuse()` is public and its safety depends
  on a caller-side contract (static geometry and `world_config` unchanged while enabled) the
  class cannot enforce; enabling it across ticks after changing static geometry would yield
  silently stale plans. The only caller honors it.
- `race_impact_feed.gd:31-37` — if a future Jolt recovery path legitimately resubmits a
  committed tick, MONOTONIC silently drops its impact attribution (null report; consumers
  read "no events"). Fail-closed for correctness, invisible for cosmetics/training. The
  choosing site (`race_jolt_backend.gd:169-177`) already carries a comment; keep it in sync.- `race_tick_profiler.gd:60` — `assert(Phase.size() == PHASE_COUNT)` is stripped in release;
  a phase added without bumping `PHASE_COUNT` would silently misindex `_samples` in a
  release-profiled lab run. Dev-only. `lap()` has no inactive guard (`:73-78`), reachable
  only via a future call-site mistake. Informational.

## Public API assessment

`set_tick_profiler` (backend and motion) and `RetryPolicy` are clean: null defaults, no
behavior change when unused, motion-level profiler attached only for the first submission
and detached immediately (`race_jolt_backend.gd:544-549`), so retries stay charged to RETRY.
`set_initial_plan_reuse` is the one API I would tighten; dev-scoped today.

## Conclusion

No important findings remain. The optimizations are value-preserving on the paths traced,
the risky removals (deep copies, fingerprint) each rest on a code-verified invariant,
cross-session and cross-car isolation is unchanged, the profiler is inert when off, and the
draft's claims match the archived logs — including the honest disclosure that the 4 ms
whole-tick p99 target is not yet met.
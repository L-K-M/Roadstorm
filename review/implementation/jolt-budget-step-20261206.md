# Independent review: J24 Jolt tick budget

Read-only review of `work/agents/jolt-budget/fix.diff` against `work/agents/jolt-budget/pristine/`, with the patched tree at `work/agents/jolt-budget/source/`. No Godot, build, export, network, agent, or file-changing command was run. Paths below are relative to the patched `source/` tree unless prefixed with `logs/`.

## Important findings

None. I found no remaining important correctness, determinism, state-leak, broken-behavior, or misleading-evidence issue in this change.

## Minor findings

- Minor: profiler phase attribution is approximate on early motion returns. `RaceMotionTick.tick()` can return before its `STATIC_PLAN`, `PAIR_RESOLVER`, or `FINAL_PLAN` lap (`src/race/race_motion_tick.gd:247`, `src/race/race_motion_tick.gd:279`, `src/race/race_motion_tick.gd:288`), while the backend subsequently labels all elapsed time `BODY_COMMIT` (`src/race/race_jolt_backend.gd:549`). `end_tick()` also charges post-tick rollback work to `TELEMETRY` (`src/race/race_tick_profiler.gd:82`). Totals remain correct, but phase-level evidence for refusal/retry ticks is not semantically exact.
- Minor: the public lower-level profiler API does not document its bracketing requirement. `RaceMotionTick.set_tick_profiler()` only attaches the object (`src/race/race_motion_tick.gd:179`); `lap()` uses `_mark_us` and `end_tick()` records samples (`src/race/race_tick_profiler.gd:61`, `src/race/race_tick_profiler.gd:70`, `src/race/race_tick_profiler.gd:82`). A direct caller that does not call `begin_tick()`/`end_tick()` gets meaningless timing. The backend uses it correctly.
- Minor: the new branches lack focused tests. Existing fingerprint tests exercise the default policy (`tools/impact_feed_lab/validate_impact_feed_lab.gd:163`), not `MONOTONIC` same-tick refusal (`src/race/race_impact_feed.gd:80`), and plan-cache invalidation is only covered indirectly through backend transaction labs (`src/race/race_motion_tick.gd:350`). Current integration evidence is strong, but these public contracts deserve direct cases.

## Review notes

- `MONOTONIC` cannot silently miss a changed same-tick impact set: it refuses every same-tick resubmission (`src/race/race_impact_feed.gd:80`). The backend calls the feed once, after `RaceState.advance_tick()` succeeds (`src/race/race_jolt_backend.gd:775`, `src/race/race_jolt_backend.gd:786`), after all motion retries. Other owners retain `FINGERPRINTED` by default (`src/race/race_impact_feed.gd:36`).
- Initial-plan reuse is scoped to one backend step and cleared on both normal and refused returns (`src/race/race_jolt_backend.gd:351`). Cache hits require matching body, hull object, exact start transform, and proposed transform (`src/race/race_motion_tick.gd:350`); retry refusals occur before body commits, and recovery does not change static geometry. Plans are read after construction.
- Removed deep copies do not introduce observable aliasing in the reviewed paths. Classic safety corrects a fresh intent in place; learned decode still copies (`src/race/classic_planner.gd:764`). Planner telemetry deep-copies correction records (`src/race/classic_planner.gd:1603`), and the planner retains no intent or telemetry reference after `plan()` returns.
- Packed route lookups preserve the old binary searches, candidate order, tie behavior, and arithmetic order (`src/race/race_simulation.gd:709`, `src/race/race_route_motion.gd:219`, `src/race/race_route_motion.gd:247`). The sample cache is invalidated when `progress` object identity changes (`src/race/race_simulation.gd:709`).
- Reused query objects reconfigure every query-dependent field; the shape-query exclusion is reset when the body RID changes (`src/race/race_world_physics.gd:507`). Ground rays likewise update both endpoints per probe (`src/simulation/ground_support_probe.gd:338`). Lazy probe sessions do not change query inputs (`src/race/race_motion_probe.gd:23`).
- The profiler is behaviorally inert when detached: both backend and motion tick default to null (`src/race/race_jolt_backend.gd:119`, `src/race/race_motion_tick.gd:163`), and timing code only reads the clock and writes profiler arrays. The public API split is acceptable, with the lower-level documentation caveat above.

## Evidence spot-check

- Parsed budget summaries reproduce the draft's unprofiled p99 values and trace hashes, for example Riviera baseline `5.883 ms` (`logs/r1-riviera/01-B.log:3`) and candidate `4.455 ms` (`logs/r1-riviera/07-C.log:3`), both with trace `49d8ce...a8bfc`.
- The profiled aggregate medians match the draft: Riviera backend p99 `5.090 -> 3.895 ms`; Canyon `5.0145 -> 3.9995 ms`. The disturbed Riviera baseline run is present at `24.992 ms` (`logs/r2p-riviera/01-B.log:3`).
- `logs/trace-pristine.jsonl`, `logs/trace-source.jsonl`, and `logs/trace-source-prof.jsonl` are byte-identical by SHA-256. The runtime trace files are also byte-identical, and `logs/labs-final/trace.log:3` reports the same final digest as pristine.
- The draft correctly discloses that the 4 ms whole-tick target is not met (`docs/evidence/jolt-budget-20261206.md:267`); the reported improvement is supported, not a budget-closure claim.

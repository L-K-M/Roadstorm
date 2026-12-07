# DeepSeek review, session decision log bound (2026-12-07)

## Round 1


## Findings

**Important**

- None found.

**Minor**

- `src/presentation/local_lobby.gd:113,127` — `poll` calls `router.tick()` twice
  per poll (once with stale frames, once with fresh frames at `dt=0.0`). Not a
  behavioral bug today: lobby `DriverCommand`s are never consumed, join edges are
  detected in the second tick, and the first tick's events only carry already
  processed stale frames. It does double the lobby decision-log growth (now
  bounded) and feeds the real `dt` to the stale sample rather than the fresh one.

## Assessment

**1. Claim correctness** — Confirmed. `race_world.gd:1390-1391`
(`advance_fixed_tick`) -> `local_race_controls.gd:332-333` (`sample_tick` ->
`_finish_tick` -> `_router.tick`) -> `input_router.gd:327` (`sample_input`) ->
`session_lifecycle.gd:1454/1477` (`_ok`/`_refuse`) -> `_record_decision:1481`.
`_decisions` is mutated only in `_record_decision` (append, and now `pop_front`);
nothing else clears it. Math holds: 4 seats x 60 Hz x 3600 s x ~0.9 KB ~= 777 MB/h.
Cross-round cup growth confirmed: `local_lobby.gd:349-365` builds `cup_controls`
once, `race_world.gd:307` reuses it via `local_cup_context`, so its lifecycle
(and log) outlive every RaceWorld.

**2. Consumers** — `decisions()` is read only by
`tools/session_lifecycle_lab/session_lifecycle_checks.gd:1351` (replay
determinism: two instances truncate identically, so still passes) and the new
test. `decision_count()` is read at `:460` (`==2`, unaffected) and `:1362`
(measurement). `telemetry()["decisions"]` is read only by the new test. No
consumer relies on the full log or on `decision_count() == decisions().size()`;
nothing in save data, results or other labs reads it. `_decision_sequence` is
incremented exactly once per `_record_decision` (`:1482`) and, like the old log,
is never reset, so it preserves the historical-total semantics.

**3. Bounded size / pop_front** — 256 is ample for the only in-repo consumer
(determinism) and any future integrator; `decisions()` stays oldest-first. `pop_front`
on a 256-element typed Array is an O(n) memmove (~2 KB), ~240 calls/s at four
seats, negligible. The verifier measured 0-byte second-half static growth.

**4. Regression test** — `tests/input/session_decision_log_bound.gd` drives the
real path (`LocalRaceControls.from_config` -> `sample_tick` -> `router.tick` ->
`sample_input`). On pristine it fails both bound checks (retained 8000 > 1024;
growth 3,728,728 B > 512 KB); on the fix it passes (retained 256, growth 0). The
512 KB threshold cleanly separates 0 vs ~3.7 MB. `ci-timeout: 120` is a supported
directive and the file is discovered under `tests/`.

**5. Other containers** — No other unbounded per-tick/per-frame container on this
path. `input_router.gd` `_events` is drained per tick (`:335`, `:367`); `_commands`,
`_frames`, `_presets`, `_join_requests`, `_join_held`, `_actions_previous` are
bounded by device/slot. `session_lifecycle.gd` `_slot_records`,
`_input_clear_pending`, `_telemetry` are slot-bounded; `player_roster.gd` `_slots`
is bounded by `MAX_PLAYERS`.

VERDICT: PASS

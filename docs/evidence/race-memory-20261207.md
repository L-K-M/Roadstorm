# Race memory growth: unbounded session decision log (2026-12-07)

Status: root cause found and fixed in `src/input/session_lifecycle.gd`,
measured headless on one development Mac. This does not close the PLAN M8
two-hour mixed-session gate: no two-hour session was run, and GPU, driver
and audio-driver memory were not measured.

## Problem

The four-view budget job (J53) measured Godot static memory growing during
a four-seat local race by 2.6 KB per tick (ticks 1,200 to 5,400) and
3.84 KB per tick (ticks 2,400 to 5,400), even with RaceSimulation's
telemetry capped. At 60 ticks per second that is hundreds of MB per hour.

## Diagnosis

Work was done on a plain snapshot of `4c1fccf` in
`work/agents/race-memory/`, with job-local probes
(`tools/race_memory_probe/`, not committed). All runs were headless with
the Dummy renderer and audio driver.

Telemetry is not the cause. Every RaceWorld mode bounds it at 600 records:
`_begin_attempt` (`race_world.gd:1259`) sets the limit at `:1299` on every
attempt, reached from `_ready`, the practice restart and `rematch`; FREE_RUN
sets it in `build`. Measured live: Quick Race, Practice, Time Attack,
Arcade Rush, local exhibition and Local Cup all run at 600. Career uses the
same path but was not run. The 600-record window is a fixed cost of about
55 MB for eight cars, not growth. `RaceSimulation.run()` callers stay
unbounded but are offline and capped at 36,000 ticks (journey, replay,
training bridge, labs).

The growth is `SessionLifecycle._decisions`. A reflection walker diff
between ticks 1,200 and 3,600 found one growing container,
`race._local_controls._lifecycle._decisions` (+9,600 records, four per
tick). The chain is `RaceWorld.advance_fixed_tick` -> `sample_os_tick` /
`sample_tick` (`local_race_controls.gd`) -> `InputRouter.tick` ->
`SessionLifecycle.sample_input` -> `_ok` -> `_record_decision` ->
`_decisions.append`. Nothing cleared the log, and `start_attempt` did not
either.

| Measurement | Result |
| --- | --- |
| Telemetry held to 1 record, local four seats | still 3.6 to 3.9 KB per tick |
| Audio torn down | unchanged |
| No rendered frames | 4.3 to 4.7 KB per tick (per tick, not per frame) |
| Solo eight-car Quick Race after the window fills | flat, -0.4 to +1.1 KB per tick |
| One / two seats | 1.00 / 2.00 records and 0.93 / 1.86 KB per tick |
| Bytes freed per record by clearing the log | 942 to 948 |
| Objects, nodes, orphans | constant; only static memory grows |

About 200 MB per seat-hour of racing, or about 800 MB per hour with four
seats, matching J53's slope. The Local Cup grows across rounds because its
controls outlive each RaceWorld (`local_lobby.gd` keeps static
`cup_controls`; RaceWorld takes them and hands them back), and the cup lobby
between rounds also grows, four records per frame with two seats.

Across races, before the fix:

| Case | Result |
| --- | --- |
| Exhibition, new RaceWorld four times | about +12 KB per race |
| Solo Quick Race three times | 118.7, 117.5, 121.0 MB, no trend |
| Local four-seat rematch three times, same RaceWorld | 213.9, 240.2, 266.7 MB (+26 MB per race); RSS 453, 486, 518 MB |
| Local Cup storm_tour, three rounds, two seats | 150.2, 178.8, 218.3 MB; RSS 462, 514, 565 MB |

## Fix

`SessionLifecycle` keeps the newest `MAX_DECISION_LOG` (256) records and
drops the oldest. `decision_count()` and `telemetry()["decisions"]` return
`_decision_sequence`, the total recorded, so they read the same as before
below the cap. The only consumers are the session lifecycle lab (counts
below 256 and a replay comparison of two identically truncated logs) and
the new test.

After the fix the four-seat slope is 0.01 to 0.03 KB per tick (about 2 to
6 MB per hour). The four-seat rematch reads 187,506 then 187,519 KB with RSS
flat at 420 MB, and the three-round cup reads 123,140 then 123,196 KB. The
containers still growing are per race and bounded (the spectacle timeline,
cleared at reset, and crossed gates, cleared each lap).

## Checks

- `tests/input/session_decision_log_bound.gd` drives four gamepad seats for
  2,000 ticks through `LocalRaceControls.sample_tick`. Coordinator run on a
  fresh `4c1fccf` snapshot: exit 1 without the fix, exit 0 with it, no
  script errors.
- On `4c1fccf` plus the fix: `ci.sh labs --tier fast` passed; 21 extended
  lobby and race rows passed. `ci.sh all` failed only the tooling
  self-test's macOS export case and its dependent inventory case (318 of
  320), the known collision under load; `tools/ci/` is unchanged. The
  combined integration candidate reran `ci.sh all`.
- The session lifecycle lab passes before and after (24 cases, 909
  checks).

## Reviews

StepFun and DeepSeek reviewed the fix independently and found no important
issue (`review/implementation/race-memory-step-20261207.md`,
`review/implementation/race-memory-deepseek-20261207.md`). Deferred minor
findings, for the controls work:

- `LobbyModel.poll` calls `router.tick()` twice per poll
  (`local_lobby.gd:113`, `:127`). That doubles lobby samples and decisions;
  the second, zero-delta sample can change `OneSlotControls` state on an
  input reversal. No user-visible failure was established.
- `InputRouter._join_requests` keeps refused join requests (full roster,
  pending cup) until a later join succeeds. It grows only with button
  presses, not per tick.
- 256 records hold about one second of four-seat history, so rare
  lifecycle events are evicted quickly; no current consumer needs more.

## Limits

Headless runs only, on a shared and loaded host where RSS is noisy.
Career, Time Attack and Arcade Rush rematch loops and a real two-hour
mixed session were not run; projections are linear from measured slopes.
Rendered Arcade Rush runs report 11 to 37 audio objects at exit, without
growth between races, consistent with the known quit-time audio teardown
(see `quarantine-raceworld-20261207.md`). The 600-record telemetry window
(about 55 MB for eight cars) is bounded but large; trimming it is a
separate decision.

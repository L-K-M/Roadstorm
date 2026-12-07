# StepFun review, session decision log bound (2026-12-07)

## Round 1


- minor: `src/presentation/race_world.gd:1390`, `src/input/local_race_controls.gd:185`: the claimed chain omits `sample_os_tick()`, which wraps `sample_tick()` in production. The remaining chain is correct.
- minor: `src/presentation/local_lobby.gd:113,126-127`: every poll with frames calls `router.tick()` twice. This is a real double-sample bug: two router ticks and normally two decisions per occupied seat per rendered frame, and the zero-dt second sample can change `OneSlotControls` state on input reversal. Current lobby code does not consume those commands, so no user-visible failure was established, but lobby log growth is doubled.
- minor: `src/input/input_router.gd:83,297,408`: `_join_requests` is another unbounded input container. Repeated join-button rising edges append until a successful `accept_join()` erases that id; full-roster and pending-cup refusals leave entries. This is pre-existing and interaction-driven, not per neutral tick.
- minor: `src/input/session_lifecycle.gd:135,1493-1495`: 256 is bounded (about 230 KiB at 0.9 KB/record), and `pop_front()` moves at most 255 references, about 61k reference moves/s at four seats and 60 Hz. It retains only about 1.07 seconds of four-seat history, so frequent samples quickly evict rare lifecycle events; no current consumer needs that history.

## Verified

- The structural leak claim is correct. `RaceWorld.advance_fixed_tick()` (`src/presentation/race_world.gd:1377-1397`) reaches `LocalRaceControls.sample_tick()` (`src/input/local_race_controls.gd:120-151,332-335`), `InputRouter.tick()` (`src/input/input_router.gd:305-335`), `SessionLifecycle.sample_input()` (`src/input/session_lifecycle.gd:803-867`) and `_record_decision()` (`src/input/session_lifecycle.gd:1481-1495`). Nothing clears `_decisions`; four seats at 60 Hz create 864,000 records/hour, about 800 MB/hour at 0.9 KB each.
- `_ok()` and `_refuse()` each call `_record_decision()` once (`src/input/session_lifecycle.gd:1454,1477,1482`). `_decision_sequence` starts at zero and has no reset, matching the old log's lifetime. `decision_count()` and telemetry now expose the total while `decisions()` exposes only the retained window.
- The only repository consumers are `tools/session_lifecycle_lab/session_lifecycle_checks.gd:460,1351,1362` and the new test. The lab's count expectation is below 256, its roughly 33-decision replay still compares complete logs, and no production, save, results, or determinism consumer requires `decision_count() == decisions().size()` or the full log.
- `tests/input/session_decision_log_bound.gd:25-54` drives the real controls/router/lifecycle path for 8,000 accepted samples. On the base, `decisions()` retains 8,000 records and fails the deterministic 1,024-record bound; expected second-half growth is about 3.7 MB versus the 512 KiB limit. The 1,000-tick warm-up and roughly 7x margin make noise-related false failures unlikely, while the size assertion is deterministic.
- Other inspected input containers are bounded: `_commands` is capped by four slots and expiry (`src/input/input_router.gd:310-313`), `_events` drains each tick (`:367-370`), roster state is slot/device bounded, and local-controls dictionaries are seat bounded. `_join_requests` is the exception noted above.

VERDICT: PASS

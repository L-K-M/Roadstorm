# Independent read-only review

Base: `bfe2ddd`. Change: `work/agents/economy-fix/fix-lc.diff`. Patched tree: `work/agents/lc-integrate/source/`.
Method: static inspection, retained logs, and read-only Python arithmetic. No Godot, builds, exports, agents, network, or HOME changes. Paths below are relative to the patched tree unless explicitly prefixed.

## Verdict

No important findings remain.

## Important findings

None.

## Minor findings

1. **Cleanup is not leak-free in every retained run.** `work/agents/lc-integrate/logs/lcap.log:7` reports 7 leaked ObjectDB instances after the 36-check pass. The committed CI log is clean (`work/agents/economy-fix/ci-out/logs/all-14-test10.log:1-6`), so this is not a false pass and the documented `lc-bfe` run remains supported, but teardown is not consistently clean. The test frees scenes and waits one frame (`tests/presentation/test_local_event_safety_cap.gd:235-240`), while solo RaceWorld teardown queues camera frees (`src/presentation/race_world.gd:2700-2714`).

2. **The longest `max_ticks` value is misstated.** `docs/evidence/economy-pacing-20261206.md:210-211` says the longest cap yields 123,900 ticks. Alpine five laps derives a 2,020.474965 s cap from `content/progression/time_attack_medals.json:8`; `src/presentation/race_world.gd:552` therefore yields 123,929 ticks. The conclusion that this is below RaceSimulation's 1,000,000 limit (`src/race/race_simulation.gd:187-188`) is unchanged.

3. **The replay drift-fixture detail is wrong.** `docs/evidence/economy-pacing-20261206.md:214-215` says the drift test uses 6,000-tick races. The RaceReplay-using drift test uses `max_ticks` 150 and 330 (`tests/handling/race_drift_phase.gd:112`, `tests/handling/race_drift_phase.gd:133`). The compatibility conclusion is unchanged because those runs are even shorter.

## Review questions

### 1. Call site and mode scope

- Local Cup fixes course and laps at `src/presentation/race_world.gd:291-297`; exhibition fixes them at `src/presentation/race_world.gd:591-605`. The new call at `src/presentation/race_world.gd:318-319` runs afterward and before simulation options are built at `src/presentation/race_world.gd:544-552`.
- The guard is `local_config != null`. The lobby is the only production builder of that handoff (`src/presentation/local_lobby.gd:1006-1011`). Practice, Time Attack, Arcade Rush, Quick Race, and Career use `event_config` without `local_config` (`src/boot/main_menu.gd:760-766`, `src/boot/main_menu.gd:1199-1211`), so this call does not affect them.
- No unintended 600 s path remains for a lobby event with a valid current reference. A one-lap exhibition still has a 600 s cap because `max(600, 3 x reference)` intentionally selects the floor (`src/modes/event_config.gd:55-56`).

### 2. Warning-only fallback

Acceptable for this change. `EventConfig.apply_reference_duration` refuses invalid, stale, unmeasured, or engine-mismatched references and resets the value to 0.0 (`src/modes/event_config.gd:75-83`, `src/modes/event_config.gd:134-139`). RaceWorld preserves the prior 600 s behavior and emits the same style of warning as the menu (`src/presentation/race_world.gd:584-588`; `src/boot/main_menu.gd:1127-1131`). The residual risk is a slow three-lap field on stale content, but no reference is guessed and the fallback is explicit.

### 3. Regression test

- The test drives the real lobby and RaceWorld, checks the Local Cup reference, cap, RaceState tick, and 30 fixed ticks, then checks the exhibition and menu modes (`tests/presentation/test_local_event_safety_cap.gd:73-164`). Static counting matches the reported 36 checks.
- It can fail: the retained unmodified-base log has exactly four failures (`work/agents/economy-fix/logs/lc-bfe/before-fix-local-cap.log:6`), the fixed log passes 36 (`work/agents/economy-fix/logs/lc-bfe/after-fix-local-cap.log:6`), and `--intentional-failure` produces 37 checks with one failure (`work/agents/economy-fix/logs/lc-bfe/local-cap-intentional.log:6`).
- Profile writes are isolated under a unique `user://` root (`tests/presentation/test_local_event_safety_cap.gd:55-64`) and menu profile paths are redirected into it (`tests/presentation/test_local_event_safety_cap.gd:205-215`). Local Cup static state is reset (`tests/presentation/test_local_event_safety_cap.gd:63`). I found no default-profile write path in the exercised lobby/local flows.
- Runtime is bounded by a 300 s CI timeout, 240-frame scene waits, 30 simulation ticks, and a 0.5 s cleanup wait (`tests/presentation/test_local_event_safety_cap.gd:2`, `tests/presentation/test_local_event_safety_cap.gd:33-35`, `tests/presentation/test_local_event_safety_cap.gd:218-232`). It does not run a full race. No standalone duration is claimed or independently measured here.
- The committed test does not itself assert the warning text or fallback; that claim rests on code inspection and the retained stale-measurement mutation log (`work/agents/economy-fix/logs/lc-bfe/m4-stale-alpine-local.log:3-12`).

### 4. Evidence and replay compatibility

- Retained logs support the follow-up counts: 36/4 before, 36/0 after, 37/1 intentional, 2 failures plus the stale warning, 4 failures with the call removed, the listed lab totals, and CI's 19 checks in 477.47 s (`work/agents/economy-fix/logs/lc-bfe/ci-all.log:814-820`).
- `reference_event_seconds` is already an EventConfig, RaceSimulation, and RaceReplay field (`src/modes/event_config.gd:46-53`; `src/race/race_simulation.gd:313-323`; `src/race/race_replay.gd:38-43`), so the format is unchanged.
- `RaceReplay.MAX_DURATION_TICKS` is 45,000 and validation rejects larger `max_ticks` (`src/race/race_replay.gd:24`, `src/race/race_replay.gd:380-390`). No `src/` or `scenes/` script uses RaceReplay. The longest Local Cup value, 75,690 ticks, is correct; the longer Quick Race/Career value is 123,929, not 123,900. The documented need for a larger replay bound remains correct.

## Validation limits

The diff's existing base files match `bfe2ddd`, and its patched files match `work/agents/lc-integrate/source/`. Runtime results were not independently reproduced because engine execution was prohibited.

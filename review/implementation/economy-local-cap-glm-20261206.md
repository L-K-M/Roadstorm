# Review: work/agents/economy-fix/fix-lc.diff (against bfe2ddd)
Scope: race_world.gd call site, warning fallback, regression test, evidence. Read-only review in work/agents/lc-integrate/source/; no Godot, builds or network.

## Verdict

No important findings. Three minor findings below; the fix does what the document claims.

## Q1: Call site (correct and correctly scoped)

- The call (src/presentation/race_world.gd:318-319) runs after both lobby paths
  finalize course and laps: Local Cup sets course and laps from `_cup_event`
  (race_world.gd:292-293); exhibitions get the course in
  `_initialize_local_config` (race_world.gd:602-603) and keep the `Config.laps`
  default of 1 (src/modes/event_config.gd:42), which nothing overrides. The
  derived value is consumed later, at the simulation build (race_world.gd:546-549).
- It cannot affect Practice, Time Attack, Arcade Rush, Quick Race or Career:
  guarded by `local_config != null`, and `local_config` coexisting with
  `event_config` is refused (race_world.gd:307-313); the lobby only builds
  exhibitions and cups (src/presentation/local_lobby.gd:270, 282), and menu
  modes pass `event_config` with `local_config == null`. Practice is doubly
  protected: `apply_reference_duration` refuses `free_run` unchanged
  (event_config.gd:134-140) and RaceWorld passes a null cap for it
  (race_world.gd:543-544). Menu modes already get the cap from main_menu.gd
  (759, 1119, 1127-1132).
- No lobby path ends at 600 s with a valid reference: with a valid measurement
  the cap is always `max(600, 3 x reference)` (event_config.gd:55-57, mirrored
  in RaceState at src/race/race_state.gd:1861 — redundant but consistent); 600 s
  survives only on refusal (stale, unmeasured, engine mismatch, catalog invalid).
  Cup rounds return to the lobby between rounds (race_world.gd:1989-1991), so
  each round re-runs `_initialize` and re-derives; the only restart paths are
  menu modes (race_world.gd:2323-2335). The derived reference also cannot trip
  `EventConfig.validate`'s 0..3600 s bound (event_config.gd:204): the largest
  possible is 5 x 134.0 + 3.5 = 673.5 s.

## Q2: Warning-only fallback — acceptable

It is the bfe2ddd behavior unchanged, so it fails safe, and it matches the
design rule "refused, never guessed" (event_config.gd:66-72). The warning names
mode, course, message and code (race_world.gd:584-591) and the record shows it
firing (stale-measurement run). Minor: it is log-only; a player slower than
1.48x reference is silently cut off at 600 s after a course edit invalidates a
measurement, with no player-facing notice.

## Q3: Test — proves the claims, can fail, isolation and runtime fine

- tests/presentation/test_local_event_safety_cap.gd drives the real lobby scene
  into RaceWorld for a Highlands cup round (Alpine, 3 laps, 2 seats, lines
  74-101) and a one-lap Stormpeak exhibition (103-122), plus the three menu
  modes (124-148). `_check_cap` (151-166) re-derives the reference via
  `EventConfig.reference_event_duration` and asserts the cap formula and tick.
- It can fail: on unmodified bfe2ddd the reference is 0.0 and the cup cap is
  600 s, failing exactly the 4 checks the record claims (cup reference, cup cap
  formula, cup above-floor, exhibition reference); the cup tick check still
  passes on the base because RaceState rounds the same way
  (race_state.gd:2328-2331 matches the test's `roundi(cap * hz)`). `_check_cap`
  reuses the same derivation function the fix calls, so it proves the plumbing,
  not the derivation; the derivation is anchored by the record's
  stale-measurement mutation run. Acceptable.
- `MIN_CHECKS = 36` (line 26) equals the exact all-pass count (cup 15 +
  exhibition 12 + menu 3 x 3 = 36); any skipped path drops below it and fails.
- Isolation: unique `user://` root per pid+usec (line 55), removed at 249-260;
  menu profile writes go under that root (205-216). Minor: `FlowScene` globals
  `profile_snapshot` and `selected_profile_slot` are never restored (57, 208) —
  harmless here. Runtime is bounded: `ci-timeout: 300` header (line 2),
  240-frame scene waits, physics disabled with 30 manual `advance_fixed_tick`
  calls (33, 35, 96-97) — deterministic.

## Q4: Evidence accuracy — one minor error

- RaceReplay.MAX_DURATION_TICKS is 45,000 = 750 s and `restore` refuses larger
  `max_ticks` (src/race/race_replay.gd:24, 383). No script under `src/` or
  `scenes/` references RaceReplay (only tools/race_replay_cli and
  tools/race_replay_lab do); `reference_event_seconds` was already a replay key
  (race_replay.gd:42).
- Numbers verified from content/progression/time_attack_medals.json: Alpine
  3-lap reference 3 x 133.998331 + 3.5 = 405.495 s, cap 1,216.485 s, max_ticks
  ceil(1,261.485 x 60) = 75,690 (as stated); Stormpeak one-lap reference
  128.399928 + 3.5 = 131.9 s, cap stays 600 (as tested); RaceSimulation bounds
  `max_ticks` to 1..1,000,000 (src/race/race_simulation.gd:187-188).
- MINOR (evidence): "a drift test with 6,000-tick races" misattributes. Those
  races are in the replay lab and CLI
  (tools/race_replay_lab/validate_race_replay_lab.gd:40,
  tools/race_replay_cli/race_replay_cli.gd:77); the drift test
  tests/handling/race_drift_phase.gd runs 1,000-tick races with 150/330-tick
  replay captures (its lines 32, 112, 133). The substantive conclusion (no
  production replay recording path; uses far below 45,000) holds.
- MINOR (pre-existing context line, unchanged by this diff): "(2,020 + 45) x
  60 = 123,900" multiplies a rounded cap; the exact Alpine five-lap cap is
  2,020.475 s, giving ceil = 123,929 ticks (still inside 1,000,000).

## Minor findings (all minor; none important)

1. Stale-measurement fallback is log-only — no player-facing signal that a
   lobby race fell back to the 600 s cutoff (race_world.gd:584-591).
2. "Drift test with 6,000-tick races" attribution error (see Q4).
3. Exhibition laps ride the `Config.laps` default of 1 (event_config.gd:42); a
   future LocalRaceConfig lap selector would silently change the derived cap.
No important findings remain.


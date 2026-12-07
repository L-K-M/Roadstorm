# DeepSeek v4 pro review rounds, race controls and manual reset (2026-12-07)

## Round 1

Reviewed the controls change (base debfeaa+audio vs source), fix.diff, the
evidence doc and the logs. No Godot run; behaviour re-derived from source and
the logs confirm the evidence.

## Findings

- minor — `src/presentation/race_world.gd:1295`: the abandon confirm still
  labels the safe choice `Keep Racing (Esc)`. Escape on that confirm closes it
  back to the pause menu, and in the keyboard/pause-menu path "Keep Racing"
  returns to the pause menu (still paused, `_resume_on_confirm_cancel=false`)
  instead of resuming. Stale copy; misleading in that path.
- minor — `src/presentation/race_world.gd:2772-2775,2971-2982`: the pause menu
  now grabs focus (new for solo), and Space is still bound to the built-in
  `ui_accept`, so Space activates the focused Pause/Resume button and resumes.
  Undocumented (CONTROLS.txt names only Enter/A). Harmless.
- minor — `docs/evidence/race-controls-20261207.md:11`: says "written against
  a47e0ed" but the tree is debfeaa (a47e0ed is an ancestor, three commits
  earlier). Stale reference only.
- minor — `src/presentation/race_world.gd:1492` vs
  `src/input/local_race_controls.gd:368`: countdown asymmetry. Solo gate is
  sampled only once RUNNING (a carried hold starts timing at GO); a local
  seat's gate samples every tick, so a local hold can fire during countdown,
  be ignored, and need re-hold. Documented in the evidence; UX quirk.
- minor — `src/race/race_jolt_backend.gd:764`: on Jolt a manual reset runs
  `_recover` after the tick's motion commits, so it lands one tick of travel
  ahead of the press, unlike kinematic. Matches Jolt's automatic recovery;
  Jolt is lab-only. Documented.

## Verified clear

- Determinism: both backends bit-identical with no reset requested (`manual`
  always false, `_finish_manual_resets(0)` a no-op); all four trace chains
  plus the cosmetic trace match base vs source in the logs.
- Reset rules: `request_manual_reset` refuses unknown/AI/non-ACTIVE/off-phase
  (`race_simulation.gd:425-434`); application gated on RUNNING+ACTIVE; one
  reset per request; hold gate latches once per hold. Kinematic `_recover`
  uses pre-tick committed distance and credits no gate: never ahead, never
  skips a checkpoint.
- Replay leak: `has_replay_telemetry()` false once `manual_reset_count>0`, and
  `RaceReplay.capture` refuses (`race_replay.gd:109`); count is per-attempt
  (fresh sim per `_begin_attempt`), no cross-rematch leak.
- Input: reset level flows through OneSlotControls fresh-press/suppression
  (`one_slot_controls.gd:153-212`), so pause/focus-loss/disconnect clear and
  re-arm; two seats have independent gates; R=race_reset/race_rematch never
  overlap; local host-only resume/leave/rematch enforced.
- Lobby: `poll` adopts frames then ticks once, so `joined` reaches the next
  poll; join requests clear per tick/decision (`input_router.gd:306-308,336-338`).
- Modes: Time Attack RESET invalidates + fresh run-up + "reset" DNF
  (`time_attack_race.gd:54-55`, `race_world.gd:1517-1522`); Arcade Rush timer
  keeps running.
- Tests/labs: three new tests fail on pristine on behaviour only (solo 61/29,
  local 25/11, lobby 29/13, confirmed in logs) and pass after; changed labs
  keep intent (unknown-button check moved to JOY_BUTTON_B; race_world J03 now
  asserts Esc pauses then menu confirms; label/key-only updates elsewhere).
- Docs: CONTROLS.txt/KNOWN_ISSUES.txt match the implemented bindings.

VERDICT: PASS

## Round 2

Reviewed `controls.diff` applied in `cv2/source` against base `cv2/base`, the
round-1 reports and the worker logs. Read-only; no Godot run. Behaviour was
re-derived from source and checked against `logs/tests-r2-{base,v1,a,b}` and
`ci-all-r2.log`.

## Findings

- No important findings.
- minor — `src/presentation/race_world.gd:1493,1507`: the solo/local hold-gate
  callers discard `_request_manual_reset()`'s return value, so a refused reset
  (the gate firing on the same tick the car finishes) only sets `_local_notice`,
  which the solo HUD never renders. Cosmetic; no state corruption.
- minor — `src/race/race_jolt_backend.gd:404,773`: if a manual reset is
  requested while the car is inside its 12-tick post-reset recovery hold, the
  proposal takes the recovery-hold branch yet the rule loop still counts it
  `manual` and re-runs `_recover()` (one extra `recovery_count`). Harmless, and
  unreachable through the 1 s gate (a fresh 60-tick hold cannot complete inside
  12 ticks); only the Practice "Reset Car" button could, and re-pausing costs
  more than 12 ticks.

## Verified clear

- Jolt manual reset (`race_jolt_backend.gd:433-440,773-781`): the car proposes
  no motion (`_zero_input`), keeps its committed body/distance/route cursor,
  earns no crossing, and the rule recovery re-places it; `place_on_route` only
  lowers `distance_m` (`minf`), never raises it. `test_jolt_manual_reset` fails
  on round 1 on the 46.545 m vs 46.152 m "never ahead" check and passes now
  (14/0), matching the log.
- Kinematic reset (`race_simulation.gd:579-584`): `_recover` uses the committed
  pre-tick distance, credits no gate, and `advance_tick` keeps lap/next-gate;
  `request_manual_reset` refuses unknown/AI/non-ACTIVE/off-phase ids.
- Countdown hold: `LocalRaceControls.cancel_reset_holds()` runs every non-RUNNING
  tick, so a carried hold times from GO (log: round 1 failed "resets one second
  after GO", now passes). Solo times from GO by sampling the gate only when
  RUNNING.
- Practice: "Reset Car" is built only when `_is_running()`, and `_rebuild_buttons`
  is triggered at the GO transition, so the countdown (racing or paused) offers
  no Reset Car (log confirms round 1 failed this).
- Confirm label: `_open_abandon_confirm` sets "Back to Pause Menu"/"Keep Racing"
  from `_resume_on_confirm_cancel`, with "(Esc)"/"(Back)" from `_gamepad_host()`.
- Time Attack: `recovery_count` change -> RESET crossing -> `_invalidate("reset")`
  -> `advance_fixed_tick` restarts via `_restart_time_attack` (submit "reset" DNF
  then `rematch`). Automatic stuck recovery takes the same path, as decided.
- Held-pause re-pause (round-1 item): `sample_tick` feeds fresh-neutral seats a
  neutral frame until their own input is neutral (`local_race_controls.gd:153-156`),
  and every pause path marks fresh-neutral, so a held Escape/Start cannot re-pause.
  Echo: `Input.is_action_pressed`/`InputEvent.is_action_pressed` default to
  `allow_echo=false`, so no repeat handling is needed.
- No-reset traces: `manual` is always false and `_finish_manual_resets(0)` a no-op
  when nothing is requested; the evidence's trace hashes confirm bit-identity.
- Tests are real: `tests-r2-base` and `tests-r2-v1` fail on the stated reasons,
  `tests-r2-a/b` and `ci-all-r2` pass (38 checks). CONTROLS.txt/KNOWN_ISSUES.txt
  match the code (R/Y one-second hold, X camera, RB rear view, reset semantics
  per mode, fresh-press race-again).

VERDICT: PASS

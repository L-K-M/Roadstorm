# One race control set and manual reset

Solo races (Quick Race, Career, Time Attack, Arcade Rush and Practice through
`RaceWorld`) and local lobby races (`LocalRaceControls`) now use one control
set, the design defaults, and every race has a manual reset that goes through
the same rule recovery as automatic recovery. The local lobby ticks its input
router once per poll, and the router no longer keeps refused join requests.
Written against main `debfeaa`; "before" is `debfeaa`. This is the second
round, after the first checkpoint review (see "Review round 1").

No human has played this. No controller hardware was available: every
gamepad step below used synthetic `InputEventJoypadButton` events or router
frames.

## Before and after

| Action | Solo before | Local before | After, every race |
| --- | --- | --- | --- |
| Pause | P / Start | Escape / Start from any seat; host also P | Escape / Start (Menu). Any local seat pauses; only the host resumes |
| Leave | Escape (confirm) / Back (confirm) | Host Escape or Back (confirm) | Pause menu Return to Menu (confirm) / Back (confirm) |
| Camera | none | C / Y | C / X |
| Rear view | none | hold Shift / RB | hold Shift / RB |
| Reset | none | R / X bound, unused | hold R / Y for one second |
| Restart (TA, AR, Practice) | R / Y at once | not offered | Pause menu Restart Run / Restart Practice |
| Practice immediate reset | none ("Reset / Restart" restarted) | not offered | Pause menu Reset Car, from GO |
| Results: race again | R / Y | host R / Y | fresh R / Y press (unchanged) |
| Results: menu | Escape / Back | host Escape / Back | Escape / Back (unchanged) |

The local pad default had camera on Y (north) and reset on X (west), the
reverse of the design; `BindingPreset.gamepad_default()` now has camera on
X and reset on Y, and its comment no longer calls X north. The game never
writes `control_presets` (there is no remapping screen), so saved profiles
carry no old pad preset; a preset written by tools keeps its stored buttons.

## Design references

- docs/GAME_DESIGN.md:9: pad south handbrake, west camera, north reset, right
  shoulder rear view, Menu pause; keyboard Space, C, R, Shift, Escape.
- :49 and :51: reset after an explicit one-second hold, at or behind valid
  progress, never skipping a checkpoint; Practice also has an immediate reset
  in its pause menu.
- :105: Arcade Rush "Reset consumes time normally".
- :107: Time Attack "A lap is invalid if ... reset is used; a reset begins a
  fresh run-up".
- :125: AI recovery "uses the same reset system as a player. It never resets
  ahead."
- :238: the tutorial teaches reset (DriveLab; unchanged here).
- PLAN.md M3.1 (remapping, preferred controls), M5.3 (menu, race, results,
  rematch flow), M8.2 (remapping edge cases, menu flows). Remapping and
  prompts stay open.

## Behaviour and decisions

- Reset path. `RaceSimulation.request_manual_reset(id)` queues one reset for
  a human car that is racing; AI and finished cars are refused. The next
  running tick takes the stuck-car branch, `_recover()`, instead of the car's
  proposed motion, on the kinematic backend and in the Jolt backend's rule
  branch. Recovery count, rule respawn immunity, planner reset, drift reset,
  pose snap and cosmetic repair therefore behave as for automatic recovery.
  `manual_reset_count` counts applied resets, and a simulation that used one
  reports `has_replay_telemetry()` false, because `run()` overrides cannot
  carry a reset.
- Never ahead. Both backends recover from the committed position before that
  tick and credit no gate in it. Kinematic discards the tick's proposal. On
  Jolt the car proposes no motion in that tick, like a car in its recovery
  hold, so its body, distance and route cursor stay where they were
  committed, and the rule recovery places it from there. Jolt's automatic
  recovery still runs after the tick's motion; that is pre-existing and left
  to the Jolt defects job.
- Hold gate. The existing `ResetHoldGate` over `OneSlotControls`'
  `reset_held` level times every hold; there is no second reset path. Solo:
  the keyboard slot carries the reset level of R or the first pad's Y, one
  gate. Local: one gate per configured seat in `LocalRaceControls`, fed that
  seat's own command, neutral when the seat is not authorized; the record's
  `reset` field names the firing seat. Pause, focus loss, reconnect and
  replacement clear the gates, and `OneSlotControls`' fresh-press rule then
  needs a new press. A reset applies only while racing: the solo gate is
  sampled only then, and `RaceWorld` clears the local gates on every
  countdown tick (`LocalRaceControls.cancel_reset_holds()`), so in both a
  hold carried through GO starts timing at GO.
- Modes. Quick Race, Career and local races keep the same live attempt and a
  classified car. Arcade Rush keeps its timer running through the hold and
  the reset. Time Attack: any reset, manual or automatic (stuck or shortcut
  recovery, the same system, :125), makes `TimeAttackRace` report a RESET
  crossing, the session invalidates with reason `reset`, and `RaceWorld`
  submits that attempt as a `reset` DNF and starts a new attempt on the
  run-up, as Restart Run does. Practice resets in place; its pause menu
  Reset Car requests the same reset with no hold and resumes. Reset Car is
  offered only from GO (the racing buttons are rebuilt at GO), because the
  simulation refuses a reset before then.
- Results keys. R / Y race again only on a fresh press on the results
  screen. A hold that began in the race sends no new press event, so it
  never races again. Escape / Back return to the menu, as before.
- Pause menu. The flow buttons are the pause menu. Pausing focuses Pause /
  Resume so arrows or the D-pad move and Enter, Space (`ui_accept`) or A
  press; the solo pad's A and a local host pad's A press the focused flow
  button because `ui_accept` has no joypad binding. Resuming rebuilds the
  buttons without focus, so Space stays the handbrake. The leave confirm
  keeps its own focus. Its safe choice names where it goes: "Back to Pause
  Menu" when opened from the pause menu, "Keep Racing" when Back opened it
  over a live race, with "(Esc)", or "(Back)" for a pad host.
- Local host keys. The host's resume, leave and race-again keys are its own
  seat preset's pause and reset bindings (plus Back on a pad), so a local
  race reads one set per device. A pause key still held after the resume it
  caused does not pause again: every pause (any seat, the host, focus loss)
  marks every seat as needing fresh neutral input, and `sample_tick` gives
  the router a neutral frame for that seat until its own input is neutral.
- Lobby. `LobbyModel.poll` adopted frames after a full-dt router tick of the
  old frames and then ticked again with dt 0. That doubled the router tick
  count and discarded the events the first tick had drained (the router's
  `joined` notification never reached the lobby). It now adopts frames and
  ticks once. The lobby lifecycle has no roster, so no lobby seat is sampled
  for driving and `OneSlotControls` state was not affected there.
- Join requests. `InputRouter._join_requests` kept every refused request
  for good. A request now lasts until `accept_join()` decides it (accepted or
  refused) or the next tick, and each device has at most one.

## Tests

New, each observed failing on `debfeaa` on behaviour (0 script errors) and
passing after. The middle column is the first-round change on `debfeaa`,
whose own tests passed: the round-2 checks fail there.

| Test | `debfeaa` | Round 1 | After |
| --- | --- | --- | --- |
| tests/input/test_race_controls_solo.gd | 70 checks, 34 failed | 70, 4 failed | 70, 0 failed |
| tests/input/test_race_controls_local.gd | 43 checks, 19 failed | 43, 2 failed | 43, 0 failed |
| tests/input/test_lobby_single_tick.gd | 29 checks, 13 failed | 29, 0 failed | 29, 0 failed |
| tests/presentation/test_jolt_manual_reset.gd | 3 checks, 1 failed (no reset API) | 14, 2 failed | 14, 0 failed |

Round 1 failed on: the confirm's "Back to Pause Menu" label, Time Attack's
automatic recovery (it went to results), Reset Car offered during the
countdown (racing and paused), the local countdown hold (it never reset), and the Jolt reset
landing 0.39 m ahead (46.545 m after 46.152 m).

- Solo uses `Input.parse_input_event` plus `Input.flush_buffered_events`:
  Escape and Start pause, the pause menu takes focus and leaving asks first,
  pad A presses the focused Resume, C and X cycle the camera, Shift and RB
  hold the rear view, R and Y reset after exactly 60 ticks and not before,
  once per hold, never ahead and with lap and gate kept, two half holds and
  a pause-interrupted hold do not reset, AI cars do not reset. The leave
  confirm reads "Back to Pause Menu (Esc)" from the pause menu and "Keep
  Racing (Esc)" from Back in a live race. Time Attack ends the lap and
  starts a run-up behind the line after a manual reset and after the stuck
  rule's automatic recovery of a car left standing; Arcade Rush keeps the
  run and the timer advances exactly one second over the hold; a hold
  carried into results does not race again, fresh R and Y do, Escape returns
  to the real menu; Practice resets in place, Reset Car resets at once, and
  after Restart Practice the countdown (racing and paused) offers no Reset
  Car until GO.
- Local drives both seats through `advance_fixed_tick(null, samples)` and
  the keyboard host's Escape through `Input.parse_input_event`: a guest's Y
  held from the countdown resets exactly 60 running ticks after GO; per-seat
  camera and rear view, R and Y resets on independent one-second clocks
  (host at tick 60, guest at tick 90), only the holding seat's car, never
  ahead, no AI reset, any seat pauses, the host's Escape resumes and pauses,
  a pause cancels a hold. After a guest's Start pause and after a focus
  loss, the host presses and holds Escape (the guest keeps Start held) for
  10 ticks after the resume and the race stays running; a fresh press in
  the frame does pause. A second race with a pad host repeats that with
  Start held; its resume is `toggle_pause()`, which the host's Start event
  calls, because a synthetic pad event has no device GUID to match the seat.
  With the fresh-neutral substitution removed from a scratch copy, the three
  held checks fail, so they detect a re-pause.
- Jolt: a moving human car (lab driver, 240 ticks after GO) gets one manual
  reset; it is at or behind its pre-tick distance and race progress, keeps
  lap and gate, no AI car resets, the AI request is refused, the request
  clears, replay telemetry is off, and 120 more ticks run without error.
- Lobby: one router tick per poll, `joined` delivered, one camera edge per
  press, refused join requests not kept.

Existing labs that encoded the old keys were updated to the new set and keep
their intent: `race_world` (racing buttons, InputMap actions, the J03 case is
now `esc_pauses_menu_confirms`: Escape pauses and never abandons, Return to
Menu asks first), `controller_input` (Y reset, X camera, RB rear view; focus
is released before the focus-loss A check), `local_exhibition` (host Escape
pauses), `time_attack_race` ("Restart Run"), `course_practice` (Reset Car and
Restart Practice), `riviera_style_all_race_worlds` ("Return to Menu") and
the `input_router` lab comment and README.

## Review round 1

Two independent reviews of the first round (`work/agents/cr-review1-step`,
`work/agents/cr-review1-deepseek`), with the coordinator's decisions:

- Jolt manual reset landed one tick ahead: fixed (see "Never ahead").
- Local host resume with Escape or Start held could re-pause: not
  reproduced. The fresh-neutral rule already covers it (see "Local host
  keys"); the round-1 change passes the new held-resume checks too, and the
  regression is now in the local test.
- Solo keys accepting `InputEventKey.echo`: refuted. The solo path uses
  `event.is_action_pressed()`, whose `allow_echo` defaults to false; no
  change.
- Local countdown hold, Practice Reset Car before GO, Time Attack
  automatic recovery, the leave confirm's label and CONTROLS.txt (Career
  Retry Round, Space on the pause menu): fixed as described above.

## Checks run

Run on 2026-12-07 with Godot 4.7.2 (`/opt/homebrew/bin/godot`), from the
job scratch directory `work/agents/race-controls` (TMPDIR and XDG dirs
under it), on a `git archive` of `debfeaa` plus this change, `--source-sha
debfeaa-controls-r2 --no-color --timeout 900`. Logs are under that
directory. Every check below exited 0, except the new tests on `debfeaa`
and on round 1, which failed as expected (see the table above).

- New tests, direct: `godot --headless --path <tree> --script
  res://tests/<dir>/<test>.gd` on `debfeaa` (`logs/tests-r2-base`), round 1
  (`logs/tests-r2-v1`) and this change (`logs/tests-r2-a`, `tests-r2-b`);
  results in the table above, no script errors.
- `ci.sh ... all` (`ci/all-r2`, `logs/ci-all-r2.log`): PASS, 38 test checks,
  including the four new tests. Three exit-time "ObjectDB instances were
  leaked" warnings: test_stability_assist_isolation (28) and
  test_race_world_seat_settings (31) leak the same on `debfeaa`;
  test_riviera_spectacles_world (39) did not leak in two direct runs on
  either tree, so it is intermittent (`logs/warncmp-r2`).
- `labs --tier fast` (`ci/fast-r2`): PASS, 115 of 115. Warnings are
  exit-time ObjectDB leaks in 8 labs plus the existing save, profile layout
  and ui_flow lines, all seen in the round-1 run, where drive and
  audio_mix_playback matched the base.
- `labs --tier extended --registry labs-ext-a.list` (`ci/ext-a-r2`): PASS,
  13 of 13: local_exhibition, local_device_replacement,
  local_cup_deferred_host, local_cup_withdrawal, local_cup_garage_live,
  local_cup_rounds, controller_input, guest_binding_precedence,
  guest_result, course_practice, time_attack_race, arcade_rush_race,
  menu_save_local_profiles. The guest labs' leaks match the base.
  menu_save_local_profiles leaked 7 objects at exit here and in 2 of 6
  direct runs with this change, 0 of 4 on `debfeaa`; `--verbose` lists them
  as audio streams and playbacks (AudioStreamWAV, AudioStreamPlaybackWAV,
  AudioStreamPlaybackPolyphonic).
- `labs --tier extended --registry labs-ext-b.list` (`ci/ext-b-r2`): PASS,
  22 of 22: riviera_style_race_world, riviera_style_all_race_worlds,
  cosmetic_terrain_race_world, career_race, quick_race_progress,
  race_world_negative_controls, cosmetic_race_integration,
  impact_feed_race_simulation, jolt_full_race, race_backend_runtime,
  seeded_race, seeded_race_full_loop, the five race_world_budget rows,
  race_world, race_world_course_selection, race_world_car_selection,
  race_world_audio, play_check. Engine errors appear only in the
  allowlisted negative cases. Exit-time leaks in five labs:
  negative_controls, budget_inventory and budget_lap_completion as in
  round 1; race_world (29) leaks the same with the round-1 change;
  quick_race_progress (56 audio playbacks) leaked on `a47e0ed` in one of
  three runs and here in every run so far.
- Both lists are rows copied verbatim from `tools/ci/labs.list`. Desktop
  rows were not run.
- The round-1 change, its tests and its checks on `a47e0ed` are superseded
  by this round.

## Determinism

With no reset pressed, the default traces are unchanged. Each was run on
`debfeaa` (`logs/r2-base`) and on this change (`logs/r2-after`). The four
chains come from the seat-assists trace probe (`godot --headless
--fixed-fps 60 --path <tree> --script res://seat_trace_probe.gd -- <mode>
<ticks> [jolt]`); the last row is
`tools/cosmetic_race_integration_lab/run_validation.sh`, which runs Godot
with `--fixed-fps 60`. Every value equals the record in
docs/evidence/seat-assists-20261206.md.

| Run | `debfeaa` | After |
| --- | --- | --- |
| Solo, kinematic, 5,400 ticks | `fe43ed06...62bc3c164` | identical |
| Solo, Jolt, 3,600 ticks | `8e7b3279...d3de52d7f16` | identical |
| Two local seats, kinematic, 3,600 ticks | `abb5aa62...f1229465fd` | identical |
| Two local seats, Jolt, 1,800 ticks | `e47cbd64...e1764426` | identical |
| COSMETIC_RACE_TRACE_IDENTICAL | `7b75e0fd...f3392` | identical |

## Limits

- No human play, no controller hardware, no on-screen prompts and no
  remapping screen. Gamepad behaviour is synthetic only.
- Career is not driven by a new test; it takes the same `RaceWorld` path as
  Quick Race, which is tested, and the `career_race` lab row was run.
- In Time Attack a car left standing for the stuck rule's three seconds is
  recovered, so the run restarts on the run-up instead of ending on results.
- The pad host's resume is tested through `toggle_pause()` (see Tests).
- The solo race reads only the first controller (device 0), as before.
- A manual reset is runtime input, not part of `RaceReplay` overrides.
- Jolt's automatic recovery (labs only, not the player default) still
  recovers after that tick's motion; it is pre-existing and left to the Jolt
  defects job. Its manual reset no longer does.
- The DriveLab tutorial already used these keyboard keys and is unchanged.

## Coordinator verification and review

The coordinator applied this diff (sha256 `99a03994...`) to a fresh
`git archive fe74ced` (main after the Jolt budget and race audio changes)
and ran, with private `TMPDIR` and XDG paths (`work/agents/cv2/`):

- the four new tests on `fe74ced` (each fails) and with the change (each
  passes, no script errors);
- the seat-assists trace probe on both trees: the four chains above are
  identical, with and without Jolt;
- `ci.sh all` and `labs --tier fast` with the change: PASS;
- 45 Jolt, AI and race consumer rows on `fe74ced` and the same rows plus
  the 27 rows this change touches on the change: PASS, and every digest
  printed by a row run on both trees is identical;
- the three touched rows that print digests (`race_world`,
  `race_world_car_selection`, `race_world_course_selection`) on
  `fe74ced` as well: PASS, and their 86 digests (3, 52 and 31) are
  identical to the change's.

With the race audio cleanup now underneath, `quick_race_progress` and
`menu_save_local_profiles` no longer print the exit-time audio leak with
this change; `race_world` still leaks 29 objects, as on the base.

Round 2 of both reviews passed. StepFun's minor (this document said every
check exited 0, although the expected base failures did not) was fixed
here. DeepSeek's two minors stay open: the solo hold gate discards a
refused reset's notice, which the solo HUD does not show (cosmetic), and
a manual reset inside Jolt's 12-tick post-recovery hold counts one extra
recovery (unreachable through the one-second hold).

# Per-seat assists and slot settings

Each human seat's slot settings now drive that seat's race: stability assist,
auto-accelerate, steering smoothing, camera, field of view and HUD scale. Local
lobby seats edit their own settings with their own device. The host's choices
save to the active saved profile; guests start from defaults and are never
saved. Time Attack and Arcade Rush records carry the assist level actually
used. AI and calibration drivers stay on Standard. Written against main
`0d73387` and rebased onto `4c1fccf` for review round 2; "base" below is
`4c1fccf` unless a section says otherwise.

No human has played or reviewed this. No controller hardware was available:
every gamepad step below used synthetic lobby frames or router samples.

## Inventory

Slot settings are `PlayerRoster.SlotSettings` (docs/GAME_DESIGN.md lines 13,
15 and 220). "Solo" is Quick Race, Practice, Career, Time Attack and Arcade
Rush through `RaceWorld`; "local" is a lobby race through `LocalRaceControls`
and `LocalRacePresentation`.

| Setting | Before (0d73387) | After |
| --- | --- | --- |
| Stability assist | Stored and validated, never read by the race | `RaceSimulation` gives a human car its own drift tuning; AI refused anything but Standard |
| Auto-accelerate | Stored, never read | Local: `LocalRaceControls` after authorization. Solo: `RaceWorld` keyboard/controller command |
| Steering smoothing | Stored, never read | Digital steering ramp per seat (`InputRouter`, solo keyboard slot); analog unchanged |
| Camera mode | Local: applied. Solo: fixed Chase | Solo: from the profile's host settings |
| Field of view | Local: applied. Solo: rig default 70 | Solo: slot FOV for every camera mode (default 75, as local) |
| HUD scale | Local: applied. Solo: 1.0 | Solo: slot HUD scale |
| Lobby editing | None; each seat loaded profile entry `slot_preferences[slot]` | Per-seat section, own device only; host loads entry 0, guests defaults |
| Saving | Nothing wrote `slot_preferences` | Host edits write entry 0 through the menu's `ProfileSession` |
| Records | TA and AR bindings hard-coded `"standard"` | Binding carries the assist label actually used |

## Behaviour

- Strong stability starts at 40 degrees of slip (Standard 50), reaches full
  effect at 70 (Standard 90) and has a 0.1 floor (Standard 0.2). It starts at
  the top of the 12 to 40 degree useful band, so ordinary drifts are untouched.
  `RaceDriftPhase.tuning_for_assist` returns stock `tuning()` for Standard.
  Standard cars keep sharing the stock tuning object; only a Strong car gets a
  copy. `initial_state()` lists `stability_assist` only when it is not
  Standard, so default captures and digests are unchanged and a Strong race
  restores with its tuning. `RaceReplay`'s exact participant shape refuses a
  Strong capture; replay is a lab tool, and no runtime path replays races.
- Auto-accelerate sets throttle to 1.0 unless brake is above 0.05, so braking
  and reverse still work. In local races it applies only to an authorized
  seat command, so a paused seat stays neutral.
- Steering smoothing maps 0 to 1 onto the digital steering ramp, 4.0 to 1.0 per
  second. 0 gives exactly the stock 4.0. Analog stick steering is not changed;
  the open settings section says so ("slows key and button steering only").
- `InputRouter.set_slot_settings` refuses invalid settings and reconfigures
  only that slot. Device reassignment keeps the slot's settings, as before.
- In the lobby each joined seat has a folded "Seat settings" line with a
  summary. Activating it opens six options for that seat. Only the seat's own
  device can focus, open or change them; left and right cycle choices. The
  sections start folded so the lobby keeps its existing layout; the first
  draft showed them open and failed the lobby lab's 100% and 150% bounds
  checks with two seats joined.
- Every lobby control ignores the mouse, and while one has focus the lobby
  consumes Godot's native GUI actions (`ui_accept`, `ui_select`, `ui_left`,
  `ui_right`, `ui_up`, `ui_down`, `ui_focus_next`, `ui_focus_prev`) before
  GUI input. This covers the seat-owned controls (car, seat settings toggle
  and options, Ready, Leave) and the host-only ones (course, Exhibition,
  Local Cup, cup, garage, transfer hosting, Confirm lineup, Back). Those
  routes carry no seat, so before this any mouse, or Enter or the arrows from
  any keyboard, could change another seat's settings, car or readiness, or
  operate a host-only control. In particular a guest could transfer hosting
  to itself and then overwrite profile entry 0 through the host save path.
- Devices act only through the polled lobby frames, which check that the
  acting device owns the seat, or is the host for a host-only control. The
  acting seat is passed on: transfer hosting uses it as the requester, never
  the roster's current host, and the other host-only callbacks refuse a
  non-host actor. A host-only signal with no acting device can only come from
  code; labs still press Confirm lineup that way.
- Back gets the same native-action guard with nobody joined, so Enter or
  Space on the focused Back of an empty lobby never leaves it: Enter joins
  the keyboard as host ("Join with A or Enter") and Space does nothing. Back
  keeps the mouse while nobody has joined. A keyboard-only player leaves by
  joining with Enter and pressing Enter on Back as host, through the lobby
  frames; Escape while joined leaves the seat, not the lobby. An Enter
  pressed and released within one frame is never seen by the lobby's polling,
  so it neither joins nor leaves.
- Consequences for every device, the owner included: Tab and Shift-Tab no
  longer move focus, Enter or Space no longer opens an option list, and the
  mouse cannot operate the lobby once a seat has joined. The arrows, D-pad,
  A or Enter on buttons, and left or right to cycle options remain, through
  the lobby frames.
- The host's change saves at once to the active saved profile's
  `slot_preferences[0]` through the profile session the main menu hands over.
  It is not saved when there is no saved profile (Guest or refused profile
  write) or while a pending result is unresolved; the notice says so. A guest
  change is never saved. Entries 1 to 3 stay in the v2 shape but are no
  longer read or written. After a host transfer the new host's edits save,
  following the "host may save" rule literally.
- Solo races read the bound profile's host settings (defaults for Guest). The
  solo default FOV moves from the rig's 70 to the slot default 75, matching
  local races. This is the one visible default change.

## Record identity decision

The assist label is the stability level, plus `+auto_accelerate` when that is
on, plus the assist tuning revision for anything but Standard: `standard`,
`strong.r1`, `standard+auto_accelerate.r1`, `strong+auto_accelerate.r1`.
Smoothing, camera, FOV and HUD scale are excluded: smoothing shapes input
like sensitivity and deadzone, which are device-preset settings outside the
key, and the others are presentation only.

- Standard keeps the exact label `standard`, so every existing Time Attack
  key (`ta1.`), Arcade Rush key (`ar1.`), ghost and medal binding is
  unchanged. No version bump is needed: both bindings already had an
  `assists` field, and only new labels produce new keys. The test pins the
  Standard Comet Riviera key computed on the base tree.
- Standard medals stay restricted to `standard` (`TimeAttackSession` already
  required it); Strong or auto-accelerate runs are separately keyed and show
  no medal.
- Arcade Rush budgets are the reference driver's (Standard) for every label;
  the label only enters the event binding.
- `PlayerRoster.ASSIST_TUNING_REVISION` (1) versions the non-Standard assist
  behaviour: the Strong stability tuning and auto-accelerate (full throttle
  while brake is at or below 0.05). The record test pins each revision's
  behaviour in an append-only table and checks the code against the current
  row, so retuning without a bump, or bumping without a row, fails. A bump
  gives every non-Standard label new record and ghost keys; Standard, the
  stock tuning every driver shares, stays exactly `standard`.

## Tests

Six new CI-discovered headless `SceneTree` tests. Each was also copied into
a fresh `4c1fccf` snapshot and run there.
New APIs are reached through `call()` so base fails on behaviour; where a
missing method aborts a section, base runs fewer checks.

| Test | Covers | Source | Base (red before) |
| --- | --- | --- | --- |
| `tests/input/test_seat_settings_input.gd` | Smoothing and auto-accelerate per seat in `InputRouter` and `LocalRaceControls`; defaults unchanged; paused seat stays neutral; replacement controller keeps the slot's smoothing | 41/0 | 32 checks, 4 failed |
| `tests/handling/test_stability_assist_isolation.gd` | Refusals (AI, unknown, non-text, no drift revision); captures and restore; Standard shares stock tuning; scripted two-human races, kinematic and Jolt (in the real Riviera course scene), where seat B's Strong changes only seat B's trajectory and lowers its peak slip | 41/0 | 41 checks, 14 failed |
| `tests/presentation/test_lobby_seat_settings.gd` | Host loads entry 0 and saves through `ProfileSession`; guest defaults, never saved; entry 1 ignored; no saved profile, or a pending result, saves nothing; after a host transfer the new host saves and the old one does not; pad and keyboard each open and change only their own seat (synthetic frames); real mouse, key and pad events pushed through the viewport cannot change any seat's settings, car or readiness, or operate any host-only control or take hosting, with plain-button controls proving the events reach GUI; the host keyboard driven by real key events through `Input` still transfers hosting, and the new host pad still switches mode; no sideways overflow at 100% and 150% | 112/0 | 69 checks, 32 failed |
| `tests/presentation/test_lobby_keyboard_join.gd` | Real key events through `Input.parse_input_event` into an empty lobby with Back focused, driving both native GUI and the lobby's own polling: Enter and Space each held 4 frames then released, and each pressed and released within one frame, never press Back or leave; held Enter joins the keyboard as host; Escape leaves the seat; Enter on Back as host leaves the lobby; a real mouse click on Back still leaves while nobody has joined | 16/0 | 16 checks, 10 failed |
| `tests/modes/test_assist_record_identity.gd` | Assist labels with the tuning revision; the revision row checked against the Strong and auto-accelerate constants directly and by behaviour either side of the brake threshold; Standard TA key pinned to its `0d73387` value; separate keys per label and per revision; Standard-only medals; AR binding and unchanged budgets | 32/0 | 18 checks, 6 failed |
| `tests/presentation/test_race_world_seat_settings.gd` | Solo Time Attack, Arcade Rush and Quick Race through `RaceWorld` with a saved assisted profile and with defaults, including the solo default FOV 75 in every camera mode; two local seats with different settings on the eight-car grid, AI on Standard | 61/0 | 61 checks, 15 failed |

The keyboard join test was also run on the round 2 change on `4c1fccf`,
before Back's exemption was removed: 4 of 16 failed (see Review round 3).
The host-only control checks were also run on the round 2 tree (round 1
rebased onto `4c1fccf`, before this guard): 13 checks failed (Back taking the
mouse, every host-only control opened or pressed by the mouse and by native
keys), and a leaked native press then left the lobby, ending the run at 103
checks. The seat native-input checks were run on the first-round tree,
before the seat guard: 8 of 86 checks failed there (mouse opening a seat's settings, readying
the guest and opening its car list; Enter readying the guest and opening its
car list; Enter, Right or the D-pad opening a seat option; native focus moves;
a mouse click opening a seat option).

## Existing labs

- `tools/local_race_controls_lab/validate_local_race_controls.gd`: its shared
  fixture set `auto_accelerate: true` for every seat, which used to be
  ignored. With auto-accelerate applied, 125 of 180 raw-throttle routing
  checks failed. The fixture now sets it to false with a comment; the other
  non-default settings stay so the settings-restore check still means
  something. 180/0 after.
- `tools/local_lobby_lab/validate_local_lobby.gd` is unchanged. An earlier
  draft with settings always open failed its two layout-bound checks; the
  folded sections fixed that (107/0).
- No other lab needed a change. The quarantined practice flow and RaceWorld
  course, car and audio labs share the solo `RaceWorld` path, which now
  applies the profile's camera, FOV 75 and HUD scale instead of fixed Chase,
  FOV 70 and HUD 1.0. None of them checks those values, and they fail the
  same way with and without this change (see below).

## Determinism

All seats on default settings. Base and this tree give identical digests,
the same on `0d73387` and on `4c1fccf`:

| Run | Chained digest (both trees) |
| --- | --- |
| Solo default quick race, kinematic, 5,400 ticks | `fe43ed06...62bc3c164` |
| Solo default quick race, Jolt, 3,600 ticks | `8e7b3279...d3de52d7f16` |
| Two local seats, kinematic, 3,600 ticks | `abb5aa62...f1229465fd` |
| Two local seats, Jolt, 1,800 ticks | `e47cbd64...e1764426` |
| Cosmetic race integration lab trace SHA-256 | `7b75e0fd...f3392` |

The probe (job-local, not in the patch) digests race state, telemetry, per-car
runtime and Jolt bodies every 600 ticks; local runs use scripted keyboard and
pad samples. The isolation test shows the non-default case: Strong on one seat
changes that car's trace and leaves the other human's trace identical.

## Checks run

All on scratch copies with Godot 4.7.2.stable.official.ed1daf0bf on macOS.
After review round 3, on `4c1fccf`:

- `ci.sh all`: PASS, 32 test checks (the six new tests included).
- `ci.sh labs --tier fast`: PASS, 115 of 115, including local_lobby,
  local_race_controls and practice_flow.
- `ci.sh labs --tier extended` on the same 9 lobby and local-race rows as
  round 2: PASS, 9 of 9.
- The trace chains and cosmetic SHA were not rerun: round 3 changed only
  lobby input handling and added a test.

Commands, from `work/agents/seat-assists/` with `env.sh` sourced;
`labs-r2.list` is the 9-row extended registry (the repository's header lines
plus those rows):

```sh
bash source/tools/ci/ci.sh --project source --out ci-out-r3 \
  --godot "$GODOT" --source-sha 4c1fccf-assists-r3 --no-color --timeout 900 all
bash source/tools/ci/ci.sh --project source --out ci-out-r3-fast \
  --godot "$GODOT" --source-sha 4c1fccf-assists-r3 --no-color --timeout 900 \
  labs --tier fast
bash source/tools/ci/ci.sh --project source --out ci-out-r3-ext \
  --godot "$GODOT" --source-sha 4c1fccf-assists-r3 --no-color --timeout 900 \
  labs --tier extended --registry labs-r2.list
```

After review round 2, on `4c1fccf`:

- `ci.sh all`: PASS, 31 test checks (the five new tests included).
- `ci.sh labs --tier fast`: two full runs each passed 114 of 115. Each failed
  one different Jolt lab (car_car_jolt_paired_contact, then road_strip_seam)
  only on the intermittent engine warning "Jolt Physics job system exceeded
  the maximum number of jobs" (open item R7), with the machine at load
  average 13 from other agents' runs. Neither lab uses code from this change,
  and each passed on rerun on this tree and on base (twice for the first).
  Every other lab, including local_lobby, local_race_controls and
  practice_flow, passed in both runs.
- `ci.sh labs --tier extended` on the 9 lobby and local-race rows: PASS, 9 of
  9: local_exhibition, local_cup_deferred_host, local_cup_withdrawal,
  local_cup_garage_live, local_cup_rounds, controller_input,
  menu_save_local_profiles, guest_binding_precedence, guest_result.
- The four trace chains and the cosmetic trace SHA match base.

After review round 1, on `0d73387`: `ci.sh all` PASS (30 checks), fast tier
111 of 111, and 12 extended rows PASS (the 9 above plus time_attack_race,
arcade_rush_race and record_entry_guard). Before round 1, 26 extended rows
passed, adding quick_race_progress, solo_config, career_wrong_token,
local_device_replacement, race_world_negative_controls, race_world,
course_practice, riviera_style_race_world, cosmetic_race_integration,
impact_feed_race_simulation, seeded_race, race_backend_runtime,
jolt_eight_car and career_race. Later rounds touched only the lobby, labels
and tests, so those rows were not rerun.

The fast tier covers the save, save recovery, menu save, pending result,
Time Attack records, ghost, session and medals, Arcade Rush timer, lobby,
local race controls and presentation, input router, roster, camera, HUD
and, on `4c1fccf`, practice flow labs.

Before round 1, on `0d73387`, the then-quarantined rows practice_flow,
race_world_course_selection, race_world_car_selection, race_world_audio and
audio_shutdown_stress were run on base and on this tree for comparison. All
five failed on both with the same failures: practice flow 2 of 55
(`synthetic_key_reached_the_input_pipeline` in both cycles), the course lab's
`missing_selection` control, the car lab's `car.trailbox` scene load, the
audio lab's profile volume engine error, and the audio stress lab (which
loads only the vehicle feedback player; live playback counts differ between
runs). Main has since repaired them; practice flow is in the fast tier above.

## Captures

From a windowed macOS run after review round 1 (Apple M4 Max, 1920x928
window; rounds 2 and 3 changed no visible element), synthetic
keyboard host and pad guest, in `work/agents/seat-assists/captures/`:
`lobby-seat-settings-folded-100.png`, `lobby-seat-settings-open-100.png`,
`lobby-seat-settings-open-150.png` and
`lobby-seat-settings-open-150-guest-focus.png`. The open captures show the
host on Hood and FOV 90 ("not saved (no saved profile)") and the guest on
Strong with auto-accelerate ("start from defaults, not saved"), each changed
by its own synthetic device. No human has reviewed them.

## Review round 1

Two independent reviews (StepFun, GLM) of the first diff. Applied:

- Assist behaviour was not versioned (StepFun important, GLM minor): labels
  now carry `ASSIST_TUNING_REVISION`, pinned by the record test (see above).
- Lobby ownership held only for polled frames (StepFun important, GLM minor):
  the mouse and native GUI guard above covers the new seat settings and the
  pre-existing car, Ready and Leave controls, with tests that push real
  `InputEventMouseButton`, `InputEventKey` and `InputEventJoypadButton`
  events through the viewport.
- Coverage: a Jolt variant of the isolation test, direct pending-result and
  host-succession save tests, and the solo default FOV 75.
- The smoothing help text in the open settings section.
- Correction: the first table gave the input test 40 checks from a stale
  log; the CI run had 41.

Declined, with reasons:

- Replay identity does not cover auto-accelerate. A replay carries the
  executed commands, which already include the assisted throttle, and
  `RaceReplay` is a lab tool with no runtime replay path.
- One profile write per host settings step. Each is a single atomic
  `ProfileSession` save after a deliberate left or right step: correct and
  infrequent.

## Review round 2

A scoped StepFun recheck confirmed the round 1 fixes and found two
important gaps, both applied:

- Host-only lobby controls still took the mouse and native GUI input, and
  their callbacks inferred the host, so a guest could take hosting and reach
  the host save path. They now have the same guard as seat controls and act
  for the device that acted (see Behaviour). The lobby test pushes real mouse,
  key and pad events at every host-only control, drives the guest pad's
  lobby frames at them, and drives the host keyboard end to end with real
  key events through `Input` and the lobby's own polling: the host keyboard
  hands hosting to the pad, then, as a guest, cannot take it back or change
  the mode, and the new host pad switches to Local Cup.
- The auto-accelerate pin probed 0.05 and 0.051, so a retune to 0.0505 kept
  passing. The record test now asserts the Strong constants and
  `AUTO_ACCELERATE_BRAKE_RELEASE` against the revision row directly, and
  probes 1e-6 either side of the code's own threshold. Setting the constant
  to 0.0505 makes it fail ("auto-accelerate brake release equals revision 1's
  row"); checked once and reverted.
- Recorded: consuming native actions removes Tab and Shift-Tab and native
  Enter on an option list for the owning device too (see Behaviour).

## Review round 3

StepFun found that in an empty lobby Back had focus and was exempt from the
native-action guard, so a native Enter or Space could leave the lobby,
contradicting "Join with A or Enter". The exemption is removed; Back keeps
the mouse while nobody has joined (see Behaviour). No other behaviour was
added: the test shows a keyboard-only player can still leave.

`tests/presentation/test_lobby_keyboard_join.gd`, observed per tree (Back
presses, then whether the lobby was left):

| Case | `4c1fccf` | Round 2 change, before | This tree |
| --- | --- | --- | --- |
| Enter held 4 frames, released | joins, then Back fires on release: leaves | joins, Back not fired | joins, Back not fired |
| Space held 4 frames, released | Back fires: leaves | Back fires: leaves | nothing |
| Enter pressed and released in one frame | Back fires: leaves | Back fires: leaves | nothing (no join) |
| Space pressed and released in one frame | Back fires: leaves | Back fires: leaves | nothing |
| Join, Escape, rejoin, Enter on Back as host | first join already left via Back | seat left, then lobby left by one polled Back press | same |
| Mouse click on Back, nobody joined | leaves | leaves | leaves |

Totals: `4c1fccf` 16 checks, 10 failed; the round 2 change before the fix
16 checks, 4 failed; this tree 16 checks, 0 failed. The existing lobby test
still passes 112 of 112.

Commands, from `work/agents/seat-assists/` with `env.sh` sourced (it sets
`TMPDIR` and `XDG_*` under the job directory, not `HOME`), where `<tree>`
is `base` (`4c1fccf`), `round3` (before) or `source` (after), and the test
file was copied into the first two and removed afterwards:

```sh
timeout 300 "$GODOT" --headless --path <tree> \
  --script res://tests/presentation/test_lobby_keyboard_join.gd
timeout 300 "$GODOT" --headless --path source \
  --script res://tests/presentation/test_lobby_seat_settings.gd
```

## Limitations

- Gamepad navigation and input are synthetic; no controller was attached.
- The mouse cannot operate the lobby once a seat has joined, not even for the
  host: a click carries no seat.
- No human play or review; no claim about how Strong or auto-accelerate feel.
- `RaceReplay` refuses Strong captures (lab tool only).
- Solo default FOV changes from 70 to 75.
- Arcade Rush uses the same budgets for every assist label.
- Profile `slot_preferences` entries 1 to 3 are unused.
- "Easier drift initiation" (docs/GAME_DESIGN.md line 11) has no slot setting
  and was not added.

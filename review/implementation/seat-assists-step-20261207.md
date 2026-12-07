# StepFun review rounds, per-seat assists and slot settings (2026-12-07)

## Round 1


Change: `work/agents/seat-assists/fix.diff` (23 files) applied on `e7804db`.
Evidence: `work/agents/sa-verify/source/docs/evidence/seat-assists-20261206.md`.
Read-only review; no runtime, build, export, network, or agent execution.
Code citations are relative to `work/agents/sa-verify/source/`.

1. Assist isolation per seat: no important defect found.
   - Local settings map by slot/participant ID (`src/presentation/race_world.gd:672-695`, `:822-830`); AI are forced to Standard (`:560-568`), and non-Standard AI/unknown assists are refused (`src/race/race_simulation.gd:217-231`). Each runtime owns its tuning (`:504-513`), including Jolt (`src/race/race_jolt_backend.gd:482-501`). Auto-accelerate is per authorized local command (`src/input/local_race_controls.gd:341-355`); solo and local paths are exclusive (`src/presentation/race_world.gd:1420-1451`).
   - Minor: replay identity covers only Strong, not auto-accelerate: `src/race/race_replay.gd:44-47`, `:344-346` rejects Strong's extra field but accepts an auto-assisted run's Standard-shaped participant record. Replaying recorded executed commands does not reapply the assist, and the evidence limits this to a lab tool (`docs/evidence/seat-assists-20261206.md:182`).
2. Default-settings determinism: no important defect found.
   - Defaults retain the stock ramp (`src/input/one_slot_controls.gd:73-88`), auto-accelerate stays off, Standard reuses stock tuning, and the participant field is omitted (`src/race/race_simulation.gd:217-231`, `:362-378`). Both backends consume the same per-runtime tuning.
   - Independently recomputed every logged checkpoint chain with `python3 -I`: all four base/source pairs have identical checkpoints and final digests, and every chain verifies (`work/agents/seat-assists/logs/post/trace-*.log`). The inspected probe really uses default settings in both solo and two-seat configurations (`work/agents/seat-assists/scratch/seat_trace_probe.gd:37-67`, `:79-84`); cosmetic logs also match `7b75e0fd...f3392`.
3. Record identity and medal/ghost keys: one important versioning finding.
   - Important: assist behavior is not versioned. `strong` is a fixed string (`src/input/player_roster.gd:139-143`) and auto-accelerate adds only a suffix (`:418-425`), while the Strong tuning constants (`src/race/race_drift_phase.gd:13-17`) and brake threshold (`src/input/one_slot_controls.gd:76-100`) can change without changing `handling_revision`/`RULE_REVISION` (`src/presentation/race_world.gd:2184-2189`). The sole protection is a comment requiring a future manual rename (`src/race/race_drift_phase.gd:13-14`). Retuning either assist would silently reuse existing record/ghost keys for different physics. Encode a tuning revision in the label/binding or derive and test it.
   - Otherwise the current identities are sound: independently recomputed the pinned Standard TA key exactly, and all four labels hash differently; TA keys include `assists` (`src/modes/time_attack_records.gd:139-172`), ghosts compare the full identity (`src/save/time_attack_ghost_store.gd:238-255`), medals require exact `standard` (`src/modes/time_attack_session.gd:342-349`), and AR keys include the full assisted binding (`src/modes/arcade_rush_records.gd:22-39`).
4. Save ownership: no important model defect found.
   - Only the current host reaches `_save_host_settings`; guest changes return before I/O (`src/presentation/local_lobby.gd:180-189`). A null session prevents unsaved-profile writes, changed settings are blocked while any result is pending, and successful writes use `ProfileSession` plus entry 0 only (`:192-208`, `src/save/profile_schema_v2.gd:127-135`). Host succession follows `host_slot()` (`src/presentation/local_lobby.gd:261-270`).
   - Entries 1-3 become inert but are preserved by the deep-copy save; the base tree has no writer for them, so no known user data is deleted.
5. Lobby input ownership: one important bypass.
   - Important: ownership is enforced only for polled keyboard/pad frames (`src/presentation/local_lobby.gd:981-999`). The new controls keep normal mouse/focus behavior, and their signals call mutators directly with no actor check (`:835-870`, `:893-944`). A pointer can therefore click another seat's toggle/options and change its settings; native GUI keyboard activation can also act on whichever control has focus because the lobby has no `_input`/`_unhandled_input` ownership guard. This can reach the host save path. Disable pointer activation for seat controls and consume/authorize native GUI events, then test real `InputEventKey`/mouse paths rather than only synthetic frames.
   - The synthetic pad path itself is seat-filtered (`:982-991`, `:1082-1090`), but that does not close the GUI bypass.
6. Test validity: tests can fail; coverage gaps remain.
   - All five accumulate explicit failures and exit nonzero (`tests/input/test_seat_settings_input.gd:24-38`, `tests/handling/test_stability_assist_isolation.gd:41-53`, `tests/presentation/test_lobby_seat_settings.gd:41-56`, `tests/modes/test_assist_record_identity.gd:29-41`, `tests/presentation/test_race_world_seat_settings.gd:30-46`). Source logs match the claimed 40/27/55/24/57 passes, CI discovers all five, and the base logs show the claimed behavioral failures; missing-new-API aborts are disclosed (`docs/evidence/seat-assists-20261206.md:90-101`).
   - Minor coverage gaps: lobby tests submit synthetic frames only (`tests/presentation/test_lobby_seat_settings.gd:172-246`), so they miss the native GUI bypass in item 5; stability isolation is kinematic-only (`tests/handling/test_stability_assist_isolation.gd:116-141`); pending-result/host-succession saves and assisted ghost round-trips are not directly tested.
7. Lab fixture change: justified; no important defect found.
   - The lab's assertions follow raw throttle through routing (`tools/local_race_controls_lab/validate_local_race_controls.gd:74-106`, `:146-152`), so auto-accelerate must be off for those expectations (`:31-37`). The change does not hide a failing assisted-routing check: the new tests explicitly cover auto-accelerate, braking, pause and replacement with it enabled (`tests/input/test_seat_settings_input.gd:117-154`). The lab still exercises other non-default settings and reports 180/0.
8. Evidence accuracy and solo FOV default: no important inaccuracy found.
   - The base chase FOV is 70 (`src/presentation/camera_rig.gd:86`), the slot default is 75 (`src/input/player_roster.gd:147`), and solo now applies 75 to every mode (`src/presentation/race_world.gd:835-841`), matching local presentation (`src/presentation/local_race_presentation.gd:419-427`). The evidence discloses this visible default change; it does not affect the simulation digests.
   - Minor: the default-settings race test checks camera, HUD and ramp but never asserts FOV 75 (`tests/presentation/test_race_world_seat_settings.gd:120-147`). The four captures match the documented folded/open, host/guest and 100%/150% states, including the unsaved notices.

Verdict: CHANGES REQUESTED; two important findings remain: lobby GUI input can bypass seat ownership, and assist behavior lacks record-key versioning.

## Round 2


Scope: revised `work/agents/seat-assists/fix.diff` in `work/agents/sa-verify2/source/` (main `8f8eaf8`; config/name ignored). Read-only static review plus `python3 -I` checks; no Godot, builds, exports, network, or agents.

1. Round-1 lobby ownership finding
   - Direct seat-control bypass is closed. `_own_for_seat()` marks every car/settings/Ready/Leave control and sets `MOUSE_FILTER_IGNORE` (`src/presentation/local_lobby.gd:611-614`). `_input()` consumes native GUI actions before GUI while such a control has focus (`:596-605`), and polled navigation still checks the acting seat (`:1019-1029`, `:1032-1037`).
   - The viewport tests exercise real mouse, key and pad events with positive plain-button controls. The round-1 log has the claimed 8 failures/86 checks; the revised log is 86/0 (`work/agents/seat-assists/logs/r1/red-round0-lobby.log`, `work/agents/seat-assists/logs/t-lobby.log`).
   - Important residual: host-only controls remain native-GUI/mouse operable by a guest. They are enabled whenever any host exists (`src/presentation/local_lobby.gd:776-785`, `:848`), have no `lobby_action`, and their callbacks infer the current host rather than the actor. In particular `_on_host_selected()` passes the current host as requester (`:1190-1199`), so a guest can transfer hosting to itself; its subsequent own-seat edit reaches `_save_host_settings()` and overwrites profile entry 0 (`:180-208`). Guests can also operate course/mode/cup/Confirm. Under the stated "reach the host save path" criterion, the disclosed host-only follow-up is important, not merely cosmetic.
   - Minor: consuming native actions removes Tab/Shift-Tab navigation and native Enter on an `OptionButton` for the owning device. Documented arrow/D-pad/A and left/right paths still work; host-only controls are otherwise not blocked by the guard.

2. Round-1 record-versioning finding
   - Labels are correct: `standard`, `strong.r1`, `standard+auto_accelerate.r1`, `strong+auto_accelerate.r1` (`src/input/player_roster.gd:436-440`). Standard stays byte-exact, and TA/AR/ghost identities include the label. I independently recomputed the pinned Standard TA key with `python3 -I`; it matches `ta1.d41eced5f4880f285c1e561f3708bab1bb19403c6e88dcea56840b123826c30c` (`tests/modes/test_assist_record_identity.gd:20`, `:108-116`).
   - Important: the auto-accelerate pin does not actually pin `AUTO_ACCELERATE_BRAKE_RELEASE`. The test probes only brake `0.05` and `0.051` (`tests/modes/test_assist_record_identity.gd:82-87`), while the code constant is `0.05` (`src/input/one_slot_controls.gd:80`). Changing it to `0.0505` leaves both probes passing, keeps the `.r1` label, and silently reuses old record/ghost keys. Assert the constant directly or probe immediately around the actual threshold. Strong's three constants and the revision/row checks are otherwise sound.

3. Other scoped checks
   - Jolt isolation, pending-result save, host-succession save, and solo FOV 75 assertions are present; source logs report 41/0, 86/0, 61/0 and 30/0 for the relevant suites. No additional important issue found in those changes.

Verdict: CHANGES REQUESTED; the auto-accelerate revision pin misses real retunes, and native host-only controls still let a non-host reach hosting and the host save path.

## Round 3


Scope: `work/agents/seat-assists/fix.diff` as present in `work/agents/sa-verify3/source/` (base `4c1fccf`; config/name ignored). Static review only; no Godot, builds, exports, network or agents. Existing test logs were not rerun.

## Findings

1. Important: the empty-lobby Back exception prevents the advertised keyboard join.
   - `_ready()` gives Back focus after `_refresh()` (`src/presentation/local_lobby.gd:589`), and `_refresh()` refocuses it (`:906-909`). With nobody joined every host-only control is disabled (`:821-829`, `:893`), leaving Back as the only enabled focusable control.
   - The new `_input()` exception returns for Back while empty (`:604-605`), so native Enter/Space reaches the button and changes scene before lobby polling can join. There is no other enabled keyboard target to reach.
   - Thus a keyboard-only user cannot become host using Enter/Space despite the lobby's “Join with A or Enter” help (`:705`) and keyboard polling (`:1051-1057`). A controller can join, and empty-lobby mouse Back still works.
   - The same latent behavior existed on main, but this round explicitly reintroduces it after round 1's blanket native guard; the new host end-to-end test joins the keyboard with synthetic frames (`tests/presentation/test_lobby_seat_settings.gd:442-443`), so it does not cover real initial keyboard entry.
   - Suggested correction: keep native Back usable by mouse when empty, but do not exempt the focused Back button from native-action consumption, or do not focus Back until a seat has joined.

2. No other important issue found.

## Recheck results

- Host authorization: every named host-only control now ignores the mouse. `_input()` consumes all relevant native GUI actions before GUI while focus is inside the lobby, except the empty-Back case above (`local_lobby.gd:601-610`, `:623-624`, `:726-790`).
- Polled guest frames cannot focus host-only controls (`:1066-1067`, `:1081-1085`). Course, mode, cup, garage, Confirm and Back also reject a non-host acting seat; transfer passes `_acting_slot` as requester (`:636-640`, `:1206-1258`). The model separately checks the requester against the current host (`:261-270`).
- Acting-seat attribution is sound: it is set only around the synchronous press/cycle callback and reset immediately afterward (`:1068-1073`). There is no deferred callback or cross-frame lifetime. Each device is resolved to its own roster slot (`:1059`); a guest cannot inherit attribution merely by sharing a frame with the host. A simultaneous second actor is evaluated only after any completed host transfer and is then the legitimate new host.
- No natural input route was found from a non-host to a host-only setting, hosting, or `_save_host_settings()`. Option popups cannot be opened natively once a seat has joined; the empty-lobby host options are disabled.
- Host regressions beyond finding 1 are intentional and disclosed: no lobby mouse operation after joining, no Tab/Shift-Tab, and no native Enter-to-open option lists. Arrow/D-pad navigation, A/Enter on buttons, and left/right option cycling remain.
- The brake-release pin is fixed: the test compares `AUTO_ACCELERATE_BRAKE_RELEASE` directly with revision row 1 (`tests/modes/test_assist_record_identity.gd:82-87`) and probes `release +/- 1e-6` (`:89-95`). Strong constants are likewise pinned directly. A retune to 0.0505 now fails the direct comparison.
- The reported viewport tests do push mouse, key and pad events at host-only controls and use positive probe controls (`test_lobby_seat_settings.gd:293-345`, `:421-552`), but all execution claims remain unverified in this read-only review.

Verdict: CHANGES REQUESTED; both round-2 authorization and constant-pin findings are resolved, but the empty-lobby Back exception blocks real keyboard joining.

## Round 4


Scope: `work/agents/seat-assists/fix.diff` as present in `work/agents/sa-verify4/source/` (base `4c1fccf`; config/name ignored). Static review only; no Godot, builds, network or agents. Existing logs were read, not rerun.

## Findings

No important or minor findings.

## Recheck results

1. The round-3 finding is resolved. `_input()` now consumes every listed native GUI action whenever focus is inside the lobby, including focused Back in an empty lobby (`src/presentation/local_lobby.gd:603-612`). The mouse bypass at `:604-605` is intentional. No keyboard or pad native-GUI route remains to press Back or another lobby control; polled lobby input is separate.
2. Mouse behavior is correct: Back is `MOUSE_FILTER_STOP` only while `host_slot == NO_HOST`, and `MOUSE_FILTER_IGNORE` after any join (`src/presentation/local_lobby.gd:892-893`). The new test covers the empty click (`tests/presentation/test_lobby_keyboard_join.gd:184-202`); the existing test checks both filter states and an actual joined-lobby click (`tests/presentation/test_lobby_seat_settings.gd:437-449`, `:541-547`).
3. No stuck keyboard-only or controller-only path was found. Empty: held Enter/A is polled and joins (`src/presentation/local_lobby.gd:1049-1059`, `:1087-1105`, `:139-152`). One-seat host: Enter/Space/A activates focused Back, while Escape/B leaves the seat (`:1064-1074`). After transfer, `_acting_slot` remains the requester (`:1066-1071`, `:1245-1251`), refresh returns focus to Back (`:904-907`), the new host can act, and the old host can still leave its seat.
4. The new test drives real input through `Input.parse_input_event()` plus `Input.flush_buffered_events()` across process frames, so native GUI and lobby polling both run (`tests/presentation/test_lobby_keyboard_join.gd:87-104`, `:123-179`). Its 16 checks are meaningful: held Enter joins without Back, held Space does nothing, same-frame taps do not leave, Escape leaves only the seat, host Enter leaves the lobby, and empty mouse Back works. Recorded logs show the reported 4/16 failures on round 2 and 10/16 on `4c1fccf`, versus 0/16 after the fix.
5. Round-2 resolutions remain intact: host-only callbacks still reject a non-host actor (`src/presentation/local_lobby.gd:634-638`, `:1079-1084`, `:1204-1256`), transfer still passes `_acting_slot` (`:1249`), and the existing ownership test remains broad (`tests/presentation/test_lobby_seat_settings.gd:421-552`). The brake-release pin still compares the constant directly and probes `+/- 1e-6` (`tests/modes/test_assist_record_identity.gd:82-95`).

Controller behavior was reviewed statically; no controller hardware or runtime verification was available.

VERDICT: PASS

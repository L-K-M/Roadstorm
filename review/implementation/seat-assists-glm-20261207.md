# GLM review, per-seat assists and slot settings (2026-12-07)

## Round 1


Scope: work/agents/seat-assists/fix.diff (23 files), applied tree at work/agents/sa-verify/source/.
Read-only review; nothing outside work/agents/sa-review-glm/ was modified. No Godot run.
## 1. Assist isolation per seat
- Stability: per-car `runtime.drift_tuning`; AI refused non-Standard (src/race/race_simulation.gd:217-227).
  Standard keeps the shared stock tuning object, Strong gets a fresh copy, and the blend-time copy
  condition now copies whichever tuning is in use, so a Strong tuning is never mutated in place
  (src/race/race_simulation.gd:230-234, src/race/race_drift_phase.gd:26-36).
- Jolt: `race_jolt_backend.gd:495` routes drift through `sim._propose_drift`, which reads
  `runtime.drift_tuning` (src/race/race_simulation.gd:893-895). Real races always pass
  `drift_phase_revision` (src/presentation/race_world.gd:605), so the revision-0 refusal never fires
  in play, either backend.
- Auto-accelerate: only an authorized slot command (src/input/local_race_controls.gd:350-356); solo
  applies it after `_keyboard_command()` returns, so the controller-wins path is covered too
  (src/presentation/race_world.gd:1447-1450). Brake above 0.05 keeps the driver's throttle
  (src/input/one_slot_controls.gd:95-101); paused seats stay neutral (test-verified).
- Smoothing: per-slot digital ramp only (src/input/input_router.gd:274-283, 410-416); 0 maps to exactly 4.0.
- Replays: `_exact_keys(raw, PARTICIPANT_KEYS)` refuses a Strong capture (src/race/race_replay.gd:345-346);
  no wrong replay possible and no runtime path replays. The isolation test drives two humans 21 m apart
  with scripted input and asserts seat A's trace is identical (test_stability_assist_isolation.gd:110-124).
## 2. Default-settings determinism
All four chained digests and the cosmetic trace re-checked against the archived logs: base and source
chains are byte-identical (logs/post/trace-{base,source}-*.log; cosmetic 7b75e0fd...f3392 matches the
runs/cosmetic-{base,source} summaries, which diff clean). `initial_state()` omits the assist field when
Standard (src/race/race_simulation.gd:374-378), so capture shapes are unchanged. The one visible default
change is solo FOV 70 -> 75 (src/presentation/race_world.gd:835-840 vs the rig's 70), disclosed;
presentation only.
## 3. Record identity and medal/ghost keys
- Labels: `assists_identity()` = stability level + `+auto_accelerate` suffix (src/input/player_roster.gd
  SlotSettings). Default settings yield exactly `standard`, so all `ta1.`/`ar1.` keys, ghosts and medal
  bindings are unchanged; the Standard key is pinned (test_assist_record_identity.gd:20) to the
  base-computed value, and that check passes on base.
- Medals: Standard-only is enforced (`TimeAttackSession` refuses non-Standard references; Strong and
  auto-accelerate get no reference). Separate keys per label; no collision. AR budgets stay the Standard
  reference's for every label; only the binding label changes (src/modes/arcade_rush_references.gd:17-24, 41).
- Finding (minor): the rule "retuning STRONG_* must rename the `strong` label" lives only in a comment
  (src/race/race_drift_phase.gd:18-24). Nothing pins the constants to the label; a future retune without
  a rename would silently mix tunings under one record key. Suggest a test asserting the label derives
  from the constants, or folding a tuning hash into the label.
## 4. Save ownership
- Host saves go through `ProfileSession` with the menu's generation baseline
  (src/boot/main_menu.gd:215; src/presentation/local_lobby.gd:192-212); a write from elsewhere is
  refused by the baseline, never overwritten (src/save/profile_session.gd:84-110).
- Guest edits apply but never save (local_lobby.gd:186-188); the no-session and pending-result gates
  return `saved: false` with a player-facing message; a refused save never reports success.
- Entry 0 only (src/save/profile_schema_v2.gd:79-134). Entries 1-3: base 0d73387 has no writer of
  `slot_preferences[1..3]` (grep of the base tree: only schema defaults plus the base lobby's reader
  at local_lobby.gd:402), so dropping the read loses nothing a user could have. Shape is preserved.
- Host succession: after a transfer the new host's edits save to entry 0, overwriting the previous
  host's saved settings while the old host's seat keeps its live settings. Disclosed; minor.
- Finding (minor): each left/right step in a settings OptionButton triggers a full profile serialize
  plus write (local_lobby.gd:936-944 -> 192-212). Correct but write-heavy; batching on close or ready
  would be kinder to disk. Not a correctness issue.
## 5. Lobby input ownership
- Every seat-settings control carries its slot in `lobby_action` meta (local_lobby.gd:845, 874);
  activation and vertical navigation are gated by `_device_can_act`, which requires the acting device's
  slot to match the control's slot (local_lobby.gd:981-988, 994-999). Left/right cycles only the focused
  control, reachable only through the same gate — the trust model of the pre-existing car/ready controls.
  The synthetic-frame test walks both devices and asserts neither can open or change the other's options.
- Finding (minor): the gate is focus-layer only. A real mouse click on another seat's OptionButton would
  still fire `item_selected` — pre-existing exposure shared with the car selectors, not introduced here.
- Finding (minor): "Steering smoothing" only moves the digital ramp; an analog stick is unaffected
  (src/input/one_slot_controls.gd:80-84). Disclosed in the evidence; the UI label does not say "digital".
## 6. Can the new tests fail, and do they test the claim
Red-on-base logs (logs/post/red-*.log) match the evidence table exactly: input 32/4, isolation 27/11,
lobby 39/11, records 16/5, race world 57/12 — all behavioral, not parse failures. Checks assert literal
values (onset 40.0 vs 50.0, ramp 1.0 vs 4.0, `saved` flags, generation bumps, digested disk state), so
they can fail. Two notes (minor):
- On base, the records test's Arcade Rush section aborts on a missing method before any check (backtrace
  in the red log); disclosed as "base runs fewer checks", but that section is only exercised on source.
- logs/t-records-base-probe.log is from an earlier test revision: 6 failures including a key-pin check
  whose pin then differed from the printed (correct) key. The evidence table cites the red log, which
  matches; the stale probe could mislead a later reader — consider deleting it.
## 7. Lab fixture change
The lab fixture's `auto_accelerate: true` was previously ignored; now live it would have rewritten the
raw-throttle routing checks it was never meant to cover. Setting it false preserves the lab's intent, and
the other non-default settings (Strong, smoothing 0.25, Hood, FOV 90, HUD 1.25) still exercise the
settings-restore path. The lab validates routing, not simulation, so no digest depends on the fixture;
auto-accelerate itself is covered by the new input test (fill, brake override, pause). Nothing is hidden;
180/0 after is consistent with the mechanism.
## 8. Evidence accuracy and the solo FOV change
- Verified against artifacts: all five new-test source/base counts, `ci.sh all` 30 checks, fast tier
  111/111, extended 26/26, quarantine parity (same 5 labs fail on both trees for the same reasons:
  ci-out-q-{base,source}/reports), the four TRACE_CHAIN digests, the cosmetic trace SHA, and both
  100%/150% captures (host Hood/90 "not saved", guest Strong+auto, focused pad option fits at 150%).
- The solo FOV 70 -> 75 change is disclosed as the one visible default change, matches the local default,
  and no doc or test pins 70. No inaccurate claim found.
## Verdict
No important findings. Five minor: the comment-only `strong` label rule, per-step profile writes, mouse
exposure of per-seat options (pre-existing pattern), smoothing not affecting analog steering (disclosed),
and one stale base-probe log. Determinism, record keys, save ownership, input isolation and the new tests
all check out against the archived evidence.

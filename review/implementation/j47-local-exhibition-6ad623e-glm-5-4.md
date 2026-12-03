# Independent review: 6ad623e "Start split-screen exhibitions from the lobby"

Scope: local multiplayer exhibition launch from the real lobby for 1-4 seats,
seat/gamepad assignment, disconnect and pause, fixed-tick command routing,
view and audio, menu/rematch/results, and reward isolation.

## Verdict

**Accept with minor findings.** No blocking defect found in the reviewed
scope. The lobby-to-race handoff, seat mapping, per-seat command routing,
shared pause on disconnect and focus loss, results and rematch, and the
non-rewarding result contract behave as the evidence claims. The findings
below are usability gaps, a misleading notice, and two hardware-dependent
risks that cannot be settled without physical controllers. None causes data
loss, reward leakage, or a soft-lock that a mouse or reconnect cannot clear.

## Source identity

- Commit `6ad623e` (`6ad623ecb13397a8d2db2fdef53fa0b9fa755ade`), parent `d400b25`.
- Snapshot `source/` verified against `git ls-tree -r 6ad623e`: 2366 blobs,
  0 mismatches, 0 extra files (command in "Reproduce").
- Reviewed only this commit's changes plus the code they call. No other
  reviewer report was opened.

## Method

- Read the full diff (`git diff 6ad623e~1 6ad623e`) and the complete current
  files: `race_world.gd`, `local_race_presentation.gd`,
  `local_race_controls.gd`, `session_lifecycle.gd`, `input_router.gd`,
  `local_race_config.gd`, `local_lobby.gd`, `event_config.gd`,
  `game_flow.gd`, `binding_preset.gd`.
- Ran one synthetic-input probe (`probe/j47_review_probe.gd`) against a
  private stage: a copy of the snapshot, private `HOME`, `XDG_*` and
  `TMPDIR`, pinned Godot `4.7.2.stable.official.ed1daf0bf`, headless,
  `--fixed-fps 60`. The probe drives the real `lobby.tscn`, emits the real
  Start button and lands in the real `race.tscn`, then calls
  `advance_fixed_tick(null, samples)` with per-seat frames and
  `_handle_local_menu_input` with synthetic key events.
- Result: **71 checks, 70 pass, 1 probe expectation wrong** (explained under
  "Verified"). Log: `probe/probe.log`.

## Findings

### 1. Minor: a disconnected host gamepad leaves every menu reachable only by mouse

- Anchor: `src/presentation/race_world.gd` `_handle_local_menu_input`
  (keyboard branch requires `owner.kind == KEYBOARD`; pad branch requires
  `event.device == owner.index and Input.get_joy_guid(...) == owner.guid`),
  `_handle_local_joy_connection`.
- The host's device owns menu authority. When the host's pad is unplugged,
  Esc/R/P are ignored (host is not the keyboard), no pad matches the
  fingerprint, and the only remaining controls are the mouse-clickable flow
  buttons on the pause and results screens. Reconnecting the same pad
  restores control. `GAME_DESIGN.md:230` asks for "reconnect, explicit
  reassignment or retirement"; only reconnect is wired, although
  `SessionLifecycle.replace_device` and `retire_slot` exist.
- Impact: a couch group whose host pad loses battery mid-race needs a mouse
  to leave the pause screen. Recoverable; partially covered by the
  evidence's "physical controllers remain separate work" note, but the
  keyboard fallback for a gamepad host would be a cheap mitigation.

### 2. Minor: "Pause / Resume (P)" cannot pause in local mode

- Anchor: `_handle_local_menu_input` handles `race_pause` only when
  `paused`, and `JOY_BUTTON_START` only when `paused`; the RACING button set
  is shared with the solo path (`_rebuild_buttons`, label "Pause / Resume (P)").
- In local mode, pause opens only through the mouse button, the abandon
  confirm (Esc/Back pauses as a side effect), or the router's preset "pause"
  action (Esc on keyboard, START on pad, `binding_preset.gd:52,64`). P and
  START resume but never open the pause. Cosmetic/label mismatch; no state harm.

### 3. Minor: reconnect notice shown even when the reconnect is refused

- Anchor: `_handle_local_joy_connection`, branch `connected and guid == owner.guid`
  sets `_local_notice = "P%d reconnected..."` regardless of the
  `device_reconnected()` result (which can refuse `DEVICE_ALREADY_AVAILABLE`).
- Misleading text only; lifecycle state is unchanged by a refusal.

### 4. Minor risk: raw OS axes are not clamped before strict validation

- Anchor: `src/input/local_race_controls.gd` `_os_frame` copies
  `Input.get_joy_axis` verbatim; `InputRouter._valid_frame` refuses negative
  pedals or |steer| > 1; `sample_tick` refuses the whole tick;
  `RaceWorld.advance_fixed_tick` turns that into a global pause with the
  notice `invalid_frame` (probe confirms, check "negative trigger sample").
- A controller reporting a slightly negative trigger at rest (platform and
  HID dependent) would pause on every tick after each resume. The previous
  single-seat path fell back to the keyboard on a refused controller sample
  (`_controller_command` returning null). Not reproducible without hardware;
  flag for controller verification on macOS.

### 5. Minor risk: identical-model pads can swap seats after a replug

- Identity is `(device_index, guid)`. `_handle_local_joy_connection` finds the
  slot by `owner.index` and then compares GUIDs. Two identical controllers
  (same GUID on platforms that derive it from vendor/product) unplugged and
  replugged in the opposite order receive swapped indices with matching
  GUIDs, so `device_reconnected` resolves the other seat. Players notice
  swapped controls; nothing is lost. Inherent to the fingerprint model;
  needs hardware confirmation.

### 6. Info: layout and post-pause hints

- Flow buttons (`_buttons` at 20,220) and the abandon panel (420,200) stay
  visible over the top-left quadrant in split-screen (pre-existing solo
  layout). After any pause every seat must release all controls once
  (design: "clears held input"); no on-screen hint says so.

## Verified (probe or inspection)

- Handoff: `local_lobby.gd::_enter_local_race` uses
  `change_scene_to_node` with `race.local_config`; `race.tscn` sets no
  `event_config`. `_initialize` refuses `event_config` plus `local_config`,
  refuses `local_exhibition` without a lineup, and checks course and car
  revisions against the lobby selection. `EventConfig` admits
  `local_exhibition` only with `configuration == "stock"`.
- Seats: sparse lineups keep identity (`{3: host, 1: local.p2, 2: local.p3}`),
  host takes grid 0, panels follow sorted seat order, participant ids are
  `sparrow.human` (host) and `local.pN`. The lobby joins to the lowest free
  slot; gaps after a leave are allowed and handled.
- View/audio: exactly N viewports on the shared `World3D`, independent
  cameras, 3 seats reserve the spare minimap, one audio listener per seat
  through `setup_multi`/`update_multi`; `executed_command` now feeds audio
  throttle for AI and human cars (Jolt path too).
- Fixed tick: one `sample_tick`/`sample_os_tick` per tick, per-slot commands
  routed through `_participant_for_slot`, camera events and rear view apply
  only to the emitting seat, countdown ignores drive inputs, an invalid
  frame refuses atomically and pauses.
- Pause/disconnect: pad loss pauses everyone with cause `disconnect`,
  resume is refused while unresolved, a wrong-GUID reconnect is refused,
  the original fingerprint reconnects, and a reconnected seat stays neutral
  until a neutral sample. Focus loss pauses. `start_attempt` is blocked by
  unresolved disconnects, including on rematch. Esc-Esc (Keep Racing)
  resumes, and an Esc still held on the next tick does not re-pause
  (neutral gate). Pause via the flow button, resume via P.
- Results: host result submitted with `mode_name == "local_exhibition"` and
  `reward_eligible == false` (`game_flow.gd::mode_allows_rewards` excludes
  it), `FlowScene.profile_snapshot` and credits unchanged, R rematches as
  attempt 2, `return_to_menu` retires the attempt and loads the real menu.
- Probe note: the one failing check ("other seats keep driving while one
  seat re-neutralises") was a wrong expectation. All seats had throttle held
  through the pause, so all correctly needed a release. Not a defect.

## Known limits

- No physical controller evidence: the gamepad menu path's GUID check
  (`Input.get_joy_guid` returns "" headless) and findings 4 and 5 are
  inspection-only.
- Headless only; no windowed capture, graphics timing, or performance
  claims. One-seat finish driven to results; multi-seat finish and the
  three-player standings map were inspected, not driven to completion.
- Only the host's result path was exercised; non-host results are not
  submitted anywhere by design.
- The harness's own lab (`tools/local_exhibition_lab`) was not rerun; its
  155/159-check claims are not independently confirmed here.

## Reproduce

```sh
# Source identity (read-only against the main checkout)
cd /Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm
git ls-tree -r 6ad623e --format='%(objectname) %(path)' > /tmp/tree.txt
# hash-object each snapshot file and compare; 0 mismatches expected

# Probe (private stage; replace SNAP with the snapshot path)
STAGE=$(mktemp -d /tmp/roadstorm-j47-review.XXXXXX)
mkdir -p "$STAGE"/{source,home,data,config,cache,tmp}
cp -R SNAP/. "$STAGE/source/"
cp probe/j47_review_probe.gd "$STAGE/source/tools/"
cd "$STAGE/source"
export HOME="$STAGE/home" TMPDIR="$STAGE/tmp" XDG_DATA_HOME="$STAGE/data" \
       XDG_CONFIG_HOME="$STAGE/config" XDG_CACHE_HOME="$STAGE/cache"
godot --version            # 4.7.2.stable.official.ed1daf0bf
godot --headless --import
godot --headless --fixed-fps 60 --script res://tools/j47_review_probe.gd
# expect: J47_REVIEW_RESULT {"checks":71,"failures":["other seats keep driving..."]}
# the single failure is the probe expectation explained above
```

# DeepSeek v4 pro review rounds, control remapping and device prompts (2026-12-08)

## Round 1

Findings: no important findings.

- minor — `tools/practice_preset_lab/macos_label_probe.gd:7-9`: the probe's `expected` uses the raw layout label (`OS.get_keycode_string(keyboard_get_label_from_physical)`) while `key_label()` applies the ASCII-printable fallback. They match on US (and letter-only) layouts but can diverge for exotic non-ASCII layouts; the desktop-tier lab `practice_preset_macos_labels` and non-US layouts were not run (disclosed). No game path is affected.
- minor — `tests/input/test_control_remap.gd:66`: one base failure ("... scripts exist") is a missing-API guard, not behaviour. The sibling base failure ("a lobby pad uses the profile's controller preset") is genuine behaviour, so the test still fails on base for the stated reason. Disclosed in the evidence.
- minor — `src/save/profile_schema_v2.gd:18` (`MAX_CONTROL_PRESETS := 8`): a profile already holding 8 tool-written `device:gamepad:*` presets makes the panel's `kind:gamepad` write a 9th entry, refused by the schema on save. Explicit refusal (status line), not a silent overwrite; edge case.

Verified:

Persistence (`control_presets.gd:130`, `main_menu.gd:593`): `with_preset` re-validates via `BindingPreset.from_bindings`, bumps generation, clears checksum; `ProfileSession.save` seals/validates (`profile_schema_v2.gd:_valid_presets`) before the atomic write. `_refuse_while_pending` blocks a save while a result is pending; conflict/stale codes mark read-only. `device:keyboard:` matches the keyboard device's own fingerprint, and `kind:gamepad` is accepted by the schema (96-char key bound) and read by `for_kind`/`for_device` in solo, lobby and panel. Old profiles (no presets) and tool per-device entries keep prior behaviour (per-device entry wins via `for_device`).

Invariants (`control_presets.gd:171-300`): `rebind` swaps or refuses; a swap that would empty another action is refused; `_changed` re-validates through `from_bindings`, so no rebind/swap/clear/restore can leave pause or any action unbound or duplicate a code. Reserved keys (Enter, KP_Enter, G, Esc-off-pause, menu keys on pause) and buttons (Back, Guide, D-pad, A-on-pause, non-standard) are refused with explicit messages. Restore/clear keep deadzone and sensitivity.

Consumers: solo `_ensure_input_actions` builds the InputMap from the keyboard preset and maps pad buttons via `SoloRaceBindings`; defaults reproduce the old physical-key InputMap exactly (`test_control_remap.gd:_old_solo_input_map`) and the lobby/tutorial read the same entries. An invalid stored preset refuses the solo race (`setup_error "Controls refused: ..."`), the lobby seat (`INVALID_PROFILE`), and makes the panel read-only; never silently defaulted.

Panel (`controls_panel.gd`): 5s listen timeout, Esc/Back/click/other-device cancel, Esc binds only on the Pause row; controller-only and keyboard-only navigation and focus return are covered end to end; all input is consumed while listening and the menu is hidden, so nothing leaks. Guest/unsaved/read-only disable slots and state why.

Prompts (`binding_labels.gd`, `race_world.gd:2855-2899`): one label helper; solo follows the last-used device (renamed in place, focus kept); local uses the host seat's router preset; rebinds rename live with no stale label.

Scope: `race_world.gd` edits are confined to binding setup and prompt text; the 52-lab digest registry and the four seat-assist trace chains are byte-identical to base.

Evidence accuracy: base/source test counts (14/2, 26/19, 47/20, 70/1 → 157/93/47/70 @ 0), trace chains and `digest-compare.txt` match the evidence document and the logs exactly.

VERDICT: PASS

## Round 2

No important findings. A, B1 and B2 are closed; the declined round-1 findings are correctly declined.

### Minor

- `src/input/solo_race_bindings.gd:60` (`from_profile`): the solo refusal
  surfaces only the first unusable entry (keyboard wins; controller is only
  used when `error` is empty). With both presets broken, the menu line names
  just the keyboard; `unusable_entries()` in the panel lists every one, and
  Repair fixes all, so the player is still routed correctly. Low impact.
- `tests/presentation/test_controls_panel.gd` `_unusable_controls()`: the
  two-press Repair confirm is exercised controller-only. Keyboard-only repair
  is untested; by inspection it is sound (the Repair button is a normal
  Button, so focused Enter/Space emits `pressed`; `_repair_armed` logic is
  input-agnostic, and `refresh()` resets it on reopen).

### Verified

- A. `ControlPresets.can_be_pressed()` (`src/input/control_presets.gd:184`)
  is correct: keyboard `code > KEY_NONE and code <= KEY_CODE_MASK` (1..(1<<25)-1,
  excluding modifier bits), pad `code >= 0 and code < JOY_BUTTON_MAX` (0..127).
  Negative codes are already rejected by `BindingPreset.from_bindings()` before
  this runs. It refuses exactly what no device sends and accepts reserved-but
  pressable codes (Enter, G, D-pad, Paddle 1, button 127), matching the tests.
  Applied in the one reader (`_stored` via `unpressable_reason`) and in
  `PracticeKeyboardPreset.has_usable_keys()`, so solo/lobby/panel and the
  tutorial now refuse identically.
- B1. Every scene-loading entry is checked: Quick Race/Time Attack/Arcade
  Rush/Practice through `_open_solo_race()` (`main_menu.gd:1347`), Career
  before the cup save (`main_menu.gd:850`), Join/Tutorial through
  `_on_join_pressed()` (`main_menu.gd:1219`), and the lobby
  (`main_menu.gd:220`). All write `_profile_status`; none is silent.
  `RaceWorld` keeps the `setup_error` backstop (`race_world.gd:306-309`).
- B2. `ControlPresets.repaired()` (`control_presets.gd:203`) deep-copies and
  touches only `control_presets` + generation/checksum; reset kind entries keep
  valid tuning via `_defaults_keeping_tuning()` (falls back to defaults on
  out-of-range values, so the result always passes `ProfileSchemaV2`). Removal
  of a `device:gamepad:<n>:<guid>` entry is right (falls back to the kind
  preset rather than silently overriding it). `main_menu._save_controls()`
  (`main_menu.gd:632`) guards guest/unsaved/read-only (`_controls_writable`),
  a pending result (`_refuse_while_pending`), and session conflict (marks
  read-only), matching the test.
- Declined round-1 findings confirmed: `_raw_frame()` (`local_lobby.gd:1077`)
  feeds only join/menu fixed keys and `poll()` only `join_request`; race-time
  sampling is `LocalRaceControls._os_frame()` (`local_race_controls.gd:391`),
  which reads every `router.preset_for()` binding. Refutation holds.
- Regressions: `digest-compare.txt` is all "identical" (race_world 3,
  race_world_car_selection 52, course_selection 31, plus the trace chains);
  defaults and valid stored presets behave as before; `race_world.gd` edits
  stay in binding setup and prompt text.
- Tests: on base the new checks fail for the stated reason
  (`tests-base/test_control_remap.log` shows the lobby attaching a seat with
  pause on KEY_NONE / button 128); final counts match the evidence
  (209/0, 121/0, 47/0, 70/0). Evidence base is `80afa9f`.

VERDICT: PASS

## Round 3

### Findings

No important findings. Findings 1, 2 and 3 are closed.

- minor: `tests/presentation/test_controls_panel.gd:387-407` exercises keyboard-only
  repair only to the conflicting-writer refusal (Enter twice arms and requests, the
  save refuses). The successful repair save is still controller-only (`:424`, A
  twice). `_repair_armed` is input-agnostic, so the risk is nil and the evidence
  discloses it; the keyboard path now covers opening Controls, focusing Repair and
  pressing Enter twice.

### Verification

- Finding 1 is closed. `control_presets.gd:76` `KEY_CODE_RANGES` matches the engine's
  key name table exactly. I diffed it against `core/os/keyboard.h` (SPECIAL = 1<<22)
  and `keyboard.cpp` `_keycodes`: printable `[SPACE..QUOTELEFT]=[0x20..0x60]`,
  `[BRACELEFT..ASCIITILDE]=[0x7B..0x7E]`, `{YEN=0xA5}`, `{SECTION=0xA7}`; special
  `[ESCAPE..F35]=[0x01..0x3E]`, `[MENU..HYPER]=[0x42..0x43]`, `{HELP=0x45}`,
  `[BACK..VOLUMEUP]=[0x48..0x4E]`, `[MEDIAPLAY..JIS_KANA]=[0x54..0x73]`,
  `[KP_MULTIPLY..KP_9]=[0x81..0x8F]`. These are exactly the 71 printable + 119
  special keys the probe lists (`key_enum_probe.log`), excluding only `KEY_NONE`, the
  `KEY_SPECIAL` base and `KEY_UNKNOWN`. No real key is refused: `KEY_GLOBE` (0x70),
  `KEY_KEYBOARD` (0x71), media (0x54..0x58), HOMEPAGE..LAUNCHMEDIA (0x59..0x5F) and
  launch (0x60..0x6F) keys all fall inside `[0x54..0x73]`; JIS yen/section are
  physical keys on JIS layouts. Non-ASCII `keycode`s can never be written by the
  panel (it stores `physical_keycode`), so refusing them on read is not a lock-out.
  No code that no key sends is accepted: the old round-2 failure codes (`KEY_SPECIAL`,
  `KEY_SPECIAL+300`, `0x3FFFFF`, `0x110000`, `KEY_UNKNOWN`) all land outside every
  range and are refused. The `KEY_UNKNOWN` exclusion is sound: it is a catch-all for
  unidentified keys, and `refusal_for` (`control_presets.gd:262`) also refuses to
  bind it, so no profile can be locked out. The rule is applied identically in the
  reader (`_stored`→`unpressable_reason`), solo (`SoloRaceBindings.from_profile`),
  lobby (`attach_device`→`for_device`), tutorial (`practice_keyboard_preset.gd:60`)
  and panel (`refusal_for`→`can_be_pressed`). Pad 0..127 unchanged.
- Finding 2 is closed. `main_menu.gd:1219` routes Join and Tutorial through
  `_join(mode)`; `tutorial_enabled` is set to `mode == JoinMode.TUTORIAL` only at
  `:1238`, after every refusal, so a refused Tutorial click changes nothing and a
  plain Join clears a stale flag. Every other menu exit (Career `:907`, Quick Race
  `:1268`, Arcade Rush `:1344`, Practice `:1388`) sets it false before leaving. The
  only other setter is `flow_scene.gd:222 start_practice`, internal to the DriveLab.
- Regressions: `_key_codes_match_engine()` (`test_control_remap.gd:2590`) is sound:
  `keycode_get_string` returns the single character for unnamed code points and
  `find_keycode` matches `_keycodes` case-insensitively, so lowercase (0x61..0x7A)
  round-trips to the uppercase key and is correctly not "named"; the below-U+110000
  loop compares exactly the right predicate, and the special branch counts 119
  (62+2+1+7+32+15). No log has an `ERROR:` or Unicode line. Defaults and valid stored
  presets behave as before; the new rule is a strict subset of round 2's, so only
  tools-written presets using unassigned codes or `KEY_UNKNOWN` (never writable by
  the panel) can newly be refused — no migration or lock-out risk. `race_world.gd`
  edits stay in binding setup and prompt text; the pad release path (`button_level`)
  is equivalent for the single-binding defaults. Trace chains are identical base vs
  final and all 52 digest rows are "identical".
- Evidence matches the logs: 281/0, 124/0, 47/0, 70/0 on source; round-2 failures are
  exactly the finding-1 codes (4194304, 4194604, 4194303, 1114112, 8388607) and the
  finding-2 tutorial flag. Base `b14c970` touches none of the 26 diff files.

VERDICT: PASS

## Round 4

Findings (none important).

Minor:
- `src/input/control_presets.gd:276-277` (pinned by `tests/input/test_control_remap.gd:412`): `refusal_for` returns "That key cannot be identified." for the four named keys the engine can in fact identify (BACKTAB/SYSREQ/GLOBE/KEYBOARD). Not user-reachable: the panel only reads `physical_keycode`/`keycode` from delivered events, and no desktop build delivers any of the four, so the string appears only in synthetic/tool paths. Cosmetic; leaving it is acceptable.

### Does finding 1 close? Yes.

Verified against the 4.7.2 engine sources:

- Range boundaries are exact. `KEY_CODE_RANGES` (control_presets.gd:88-92) is 13 inclusive ranges covering the printable keys (Space..` , `{`..`~`, Yen, Section) and the special keys with the four refusals as gaps: `[ESCAPE,TAB]` (0x01-0x02, stops before BACKTAB 0x03), `[BACKSPACE,PRINT]` (0x04-0x0A, stops before SYSREQ 0x0B), `[CLEAR,F35]` (0x0C-0x3E), `[MEDIAPLAY,LAUNCHF]` (0x54-0x6F, stops before GLOBE 0x70/KEYBOARD 0x71), `[JIS_EISU,JIS_KANA]` (0x72-0x73). Special count = 2+7+51+2+1+7+28+2+15 = 115 = 119 named - 4 refused. No off-by-one at any split (checked every adjacent gap: 0x03, 0x0B, 0x3F, 0x44, 0x46-0x47, 0x4F-0x53, 0x70-0x71, 0x74-0x80, 0x90).
- Every refused key is genuinely undeliverable on desktop. The coordinator's audit.py (rerun by me) reports only SYSREQ/GLOBE/KEYBOARD/UNKNOWN absent from all desktop input maps; UNKNOWN is separately refused. BACKTAB appears in `xkeysym_map[XK_ISO_Left_Tab]` (key_mapping_x11.cpp:38) and `xkb_keycode_map[XKB_KEY_ISO_Left_Tab]` (key_mapping_xkb.cpp:44) but is rewritten to TAB (keycode and physical) before dispatch on all three X11 paths (display_server_x11.cpp:4069/4151/4289) and in Wayland (wayland_thread.cpp:285-288). macOS lists SYSREQ and BACKTAB only in the output table `keycode_map` (key_mapping_macos.mm:199,206); its input `keysym_map` and `translate_key`/`remap_key` never produce them, and physical_keycode is `translate_key` (godot_content_view.mm:706). Windows never maps them.
- Every accepted special key appears in at least one desktop input map and is not rewritten, so the accepted set is deliverable.
- Applied identically everywhere through the one rule: `can_be_pressed` feeds `unpressable_reason` -> `_stored`/`for_kind`/`for_device` (reader), `solo_race_bindings.gd:53,56,58`, `local_lobby.gd:106`, `practice_keyboard_preset.gd:61`, and the panel's `refusal_for`/`rebind` plus `for_kind`/`unusable_entries` (controls_panel.gd:126,129).

### Regressions

- A preset that round 3/base could hold (only tools-written; the panel could never listen these keys) with one of the four keys now refuses on load with a clear message ("... is bound to key code N, which no keyboard can send") and is offered Repair (`repaired()` resets to defaults keeping deadzone/sensitivity). Handled and tested (`_unassigned_keys`, `_lobby_unpressable`).

### Tests

- New checks fail on round 3 for the stated reason and pass on round 4: `tests-r3/test_control_remap.log` = 326 checks / 29 failures, all four keys (4194307=Backtab, 4194315=SysReq, 4194416=Globe, 4194417=On-screen keyboard) plus the 119-not-115 count; `tests-src-a/test_control_remap.log` = 326 / 0. `_key_codes_match_engine` asserts accepted/undelivered are disjoint, all named, together 119; boundary additions in `_unassigned_keys` cover the new split points (TAB, BACKSPACE, PRINT, CLEAR, LAUNCHF, JIS_EISU). Evidence matches logs.

VERDICT: PASS

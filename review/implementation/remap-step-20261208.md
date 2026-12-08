# StepFun step-5 review rounds, control remapping and device prompts (2026-12-08)

## Round 1

- important: `src/input/control_presets.gd:254` accepts schema-valid stored codes without the panel's usability/reservation checks. `BindingPreset.from_bindings()` accepts `KEY_NONE` and arbitrary nonnegative pad buttons, so a tools-written keyboard preset with `pause: [KEY_NONE]` passes the profile schema and `SoloRaceBindings.from_profile()` (`src/input/solo_race_bindings.gd:52`) and starts a race with no usable pause binding. Practice explicitly rejects this case at `src/input/practice_keyboard_preset.gd:56`, but the new shared reader does not. Add stored-preset validation and a regression for an unidentifiable key/button.
- important: the local lobby's real OS sampler still enumerates only default keys/buttons (`src/presentation/local_lobby.gd:1077`, especially `:1080` and `:1092`). Although `attach_device()` now installs the saved preset, `_process()` feeds `_raw_frame()` into the router, so remapped inputs such as `I` or `LB` never reach a joined seat. The new lobby test injects synthetic frames and therefore misses this production path. Sample every binding from `router.preset_for(device)`, as `LocalRaceControls._os_frame()` already does.
- important: a refused solo preset has no player-visible error path. `src/presentation/race_world.gd:285` returns before `_initialize()` and only writes `setup_error` to the log; no HUD, message or menu is created. This is reachable with a schema-valid tools-written per-device entry whose `device_kind` disagrees with its `device:gamepad:` key: `src/input/solo_race_bindings.gd:55` selects it and `control_presets.gd:246` refuses it. The evidence's "Controls refused" setup error therefore does not give the player the claimed clear message or recovery route.
- important: the evidence is for the wrong delivered base. `docs/evidence/remap-20261207.md:5` and `:142-160` identify `c951beb` and its worker trees, while the supplied base/source are `80afa9f` and include the later Jolt/CI changes. The logged PASS, trace and 52-row digest results therefore do not verify this delivered tree; rerun the stated checks against `80afa9f` and update the evidence.
- minor: `src/input/input_router.gd:223` gives a mid-race replacement controller `BindingPreset.for_device()` instead of the saved controller preset. The evidence and `KNOWN_ISSUES.txt` disclose this, but it remains a local-race consumer gap until the next race.

Coverage: full diff and new tests read; persistence/schema, rebind invariants, consumers, panel input/focus and prompts reviewed; worker logs spot-checked. No Godot, builds, network or agents run. `race_world.gd` edits are local to binding setup and prompt text.

VERDICT: CHANGES REQUIRED: stored-preset validation, lobby OS sampling, visible solo refusal, and evidence for 80afa9f

## Round 2

### Findings

- important: `src/input/control_presets.gd:168` still accepts `KEY_SPECIAL`, the base sentinel for special-key codes, because it only checks `1..KEY_CODE_MASK`. No device emits `KEY_SPECIAL` as a key, so a tools-written `pause: [KEY_SPECIAL]` still passes the shared reader, starts a solo race without a usable pause, and is not offered for repair. Exclude the sentinel and add reader/solo/tutorial regressions.
- minor: `src/boot/main_menu.gd:1392` sets `FlowScene.tutorial_enabled = true` before the new Join controls refusal. A refused Tutorial click therefore leaves tutorial mode armed; after repair, an ordinary Join can unexpectedly open the tutorial. `tests/presentation/test_controls_panel.gd:374` manually clears the flag after every refusal, masking this state leak. Set the flag only after validation succeeds, or restore it on refusal.

### Verification

- B1 covers every normal solo race-scene entry: Quick Race, Time Attack, Arcade Rush and Practice through `_open_solo_race()`, plus Career's direct load; Join/Tutorial and the local lobby are checked too. Rematch reuses the existing scene. The only remaining log-only refusal is the disclosed pad-0 hotplug/direct-RaceWorld backstop.
- B2's candidate is a deep copy, changes only `control_presets`, generation and checksum, and is sealed by the existing session save. Guest, unsaved, read-only, conflicting-writer and pending-result paths cannot publish it. Removing a broken per-device entry correctly restores kind-preset precedence. Repair focus and two-press handling are sound for both input devices.
- Round 2 does not touch `race_world.gd` or the simulation; the delivered `race_world.gd` is byte-identical to round 1. Logged default trace chains and all 264 compared digests are unchanged.
- A and B1 fail on round 1 for the logged reasons. B2 is not independently isolated on round 1 because `_unusable_controls()` returns after Quick Race leaves the menu, but round 2 exercises repair, conflict refusal and post-repair race entry. Reported test counts, trace chains and digest results match the logs; changed implementation/test files match the tested `r2/final` tree. Pending-result repair remains unexercised end to end, as disclosed.

VERDICT: CHANGES REQUIRED: KEY_SPECIAL bypasses stored-preset validation

## Round 3

### Findings

- important: `src/input/control_presets.gd:78` still accepts `KEY_BACKTAB`, `KEY_GLOBE` and `KEY_KEYBOARD`, although no desktop/Linux keyboard path delivers them as `keycode` or `physical_keycode`. Linux rewrites `KEY_BACKTAB` to `KEY_TAB` before dispatch, and `KEY_GLOBE`/`KEY_KEYBOARD` occur only in the Apple embedded driver, not macOS, Windows, X11 or Wayland. Thus a tools-written `pause: [KEY_GLOBE]` still passes the reader and starts a race without usable pause, so finding 1 is only partially closed. Use the actual desktop/Linux deliverable set, or explicitly exclude these codes, and make `_key_codes_match_engine()` test deliverability rather than equating the name table with it.
- minor: `docs/evidence/remap-20261207.md:253` says round 2 accepted `KEY_UNKNOWN` and failed for it. Round 2's upper bound was `KEY_CODE_MASK` (`0x7FFFFF`), while `KEY_UNKNOWN` is `0xBFFFFF`, so that case already passed. The round-2 log has 36 failures for the other four unassigned codes and the absent range list, with no `KEY_UNKNOWN` failure. Correct the evidence claim.

### Verification

- Finding 1 otherwise works as intended: the ten ranges exclude `KEY_NONE`, `KEY_SPECIAL`, unassigned codes and modifier bits. The reader, solo setup, lobby attachment, tutorial preset and panel refusal all use the same `can_be_pressed()` rule.
- Non-ASCII layout characters are not rejected real keycodes: macOS and Linux put them in `unicode`/`key_label`, while `keycode` is ASCII or a named key and `physical_keycode` is a scancode-derived `Key`. Yen and Section are included. Media, launch, Globe-adjacent JIS and function-key codes were checked against the platform maps.
- Rejecting `KEY_UNKNOWN` is a reasonable explicit safety decision: Windows can emit that ambiguous sentinel, but it does not identify one binding. The panel now refuses it before saving; existing tools-written entries are visibly refused and repairable rather than silently starting an unusable race.
- Finding 2 is closed. `main_menu.gd:1219` assigns the flag only after validation and a successful JOIN decision, and every plain Join assigns false. Other solo/lobby menu entries clear it. `FlowScene.start_practice()` still assigns before START_RACE, but a later menu Join overwrites that value, so it cannot leak tutorial mode into Join.
- Defaults remain within the accepted set. Solo InputMap setup now clears old events before installing the selected preset; with defaults the resulting events match base. No simulation code changed. The four logged trace chains and all 264 compared digests are identical between base and source.
- No automatic migration was added. Round-2 tools-written presets using non-enum codes or `KEY_UNKNOWN` now require Repair; normal panel-produced desktop presets and shipped-base profiles are unaffected. An exotic Windows key with no physical mapping can no longer be saved, which is safer than round 2's unusable saved binding.
- The new tests fail on round 2 for the intended invalid-code and tutorial-state reasons, and the source logs show 281/0 and 124/0. Keyboard-only Repair exercises Enter opening, two-press arming and conflict refusal; successful repair remains covered controller-only. The Unicode sweep is sound for comparing against the engine name table, but cannot establish hardware deliverability, as the first finding demonstrates.
- Evidence counts, trace chains, digest results and the tutorial failures match the inspected logs. This was read-only inspection; no Godot, builds, network or other agents were run. Unchanged full-change areas were spot-checked against the round-2 reviews rather than re-audited exhaustively.

VERDICT: CHANGES REQUIRED: named-but-undeliverable keycodes still pass validation

## Round 4

### Findings

No important or minor findings.

### Verification

- Finding 1 is closed. `src/input/control_presets.gd:88-92` has 13 exact inclusive ranges: 71 printable codes and 115 special codes. The boundaries exclude only `KEY_NONE`, `KEY_SPECIAL`, `KEY_UNKNOWN`, unassigned gaps, and the four newly refused named codes; no off-by-one at `BACKTAB`, `SYSREQ`, `GLOBE`, or `KEYBOARD`.
- The engine-source audit agrees. `core/os/keyboard.cpp:41-245` names 71 printable and 120 special entries including `UNKNOWN`, hence 119 excluding it. The coordinator scan reports only `SYSREQ`, `GLOBE`, `KEYBOARD`, and `UNKNOWN` absent from all desktop input maps. Every remaining special key occurs in at least one Windows, macOS, X11, or XKB map.
- `BACKTAB` is correctly excluded despite appearing in X11/XKB tables: `platform/linuxbsd/x11/display_server_x11.cpp:4289-4292` and `platform/linuxbsd/wayland/wayland_thread.cpp:285-289` rewrite both keycode and physical_keycode to `TAB` before dispatch. macOS maps hardware keycode 0x30 to `TAB`; its `BACKTAB` entry is only in `keycode_map`, used for native-string output (`platform/macos/key_mapping_macos.mm:121,197-206,424-429`). `SYSREQ` is likewise output-table-only on macOS and absent from the other desktop input maps.
- The rule is shared unchanged by the reader and repair listing (`control_presets.gd:192-227,363-390`), solo setup (`src/input/solo_race_bindings.gd:51-67`), lobby attachment (`src/presentation/local_lobby.gd:106`), tutorial validation (`src/input/practice_keyboard_preset.gd:47-61`), and panel refusal (`control_presets.gd:274-303`). Solo refusal equality checks in the new loop are weaker in isolation, but the accompanying reader assertion makes the round-3 failure and round-4 behavior unambiguous.
- No newly refused code could be produced by the panel through desktop input, so no panel-written preset is newly locked out. A tools-written round-3/base preset using one now visibly fails menu entry checks, is listed by `unusable_entries()`, and can be reset through the existing two-press Repair save path. Read-only/conflict handling and defaults remain intact.
- The round-3-to-round-4 code delta is limited to the range splits and test/comment updates. Defaults stay inside the accepted set. The supplied logs show the four trace chains unchanged and all 60 digest rows identical.
- `tests/input/test_control_remap.gd:383-456` adds the four codes to lobby, reader, repair, tutorial, panel, and pressability checks, and verifies accepted/refused special keys are named, disjoint, and total 119. The round-3 log has exactly 29 failures for the four keys plus the 119-versus-115 count; round 4 reports 326/0. The other three direct suites remain 124/0, 47/0, and 70/0.
- Evidence counts, failure attribution, trace chains, CI summaries, digest comparison, and release-package results match the inspected logs. This was read-only source/log inspection; no Godot, builds, network, or other agents were run. Unchanged full-change areas were spot-checked against the round-3 reviews rather than re-audited exhaustively; no hardware or visual verification was performed.

VERDICT: PASS

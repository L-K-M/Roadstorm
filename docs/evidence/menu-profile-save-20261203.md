# Main-menu profile settings round-trip evidence (2026-12-03 task)

## Scope

Bounded M5.3 menu integration by job `510f6518-97d8-4636-9fbf-5c3da47d7b1d`.
The existing main menu now loads and saves display name, music volume, effects
volume and units through the committed `ProfileStore`. The existing Driving Lab
and Quit controls remain. No game/race scene, full mode flow, Git branch,
worktree or other agent's files were changed.

Files: `src/boot/main_menu.gd`, `scenes/main_menu.tscn`,
`tools/menu_save_lab/README.md`, `tools/menu_save_lab/menu_profile_checks.gd`,
`tools/menu_save_lab/run_validation.sh`, and this evidence file.

## Environment and exact final command

Host: macOS 27.0.1, arm64. Engine verified as
`4.7.2.stable.official.ed1daf0bf` from
`work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot`.
Final run completed at approximately `2026-12-02T23:16:41Z` (the task identifier uses 2026-12-03).

```sh
tools/menu_save_lab/run_validation.sh \
  --log work/agents/510f6518-97d8-4636-9fbf-5c3da47d7b1d/validator.log
```

The runner staged
`work/agents/510f6518-97d8-4636-9fbf-5c3da47d7b1d/menu-save-stage.ivRhn0`,
used the coordinator Godot lock, private HOME/TMP/XDG directories and a 120-second
per-call watchdog, checked the engine version, imported headlessly, then ran the
validator and deliberate-failure control. Real `user://` primary/backup writes
were confined to the stage. Scratch was removed afterward. The live `.godot/`
cache was not used.

Result: exit **0**.

```text
MENU_PROFILE_SUMMARY {"checks":34,"checks_failed":0,"failures":[],"pass":true}
[menu-save-lab] deliberate failure rc=1 (nonzero expected)
[menu-save-lab] PASS
```

The deliberate-failure control printed one deliberately false check, a
`"pass":false` summary and exited 1. The runner requires nonzero exit, a false
summary and the deliberate-failure marker. An exit 0, missing summary or wrong
failure marker fails the run.

## Behavior covered

- Missing primary/backup shows `Racer One`, 0.75 music, 0.5 effects and metric,
  with a friendly no-saved-profile message rather than an error.
- The committed `assets/fonts/roadstorm_ui.ttf` is the menu Theme default for
  all controls and labels; `allow_system_fallback` is set false.
- Default geometry and every leaf control fit the 960x540 headless window; the
  centered panel also fits a 640x360 logical viewport (960x540 at 150% scale).
  This was re-verified after the 2026-12-03 layout repair; see
  `docs/evidence/menu-visual-proof-20261203.md`.
- A real save writes generation 1 with `Racer Two`, 0.25 music, 0.9 effects and
  imperial through the versioned store. Scene removal/free followed by a new
  scene instance restores those exact values.
- A whitespace-padded name is refused with an actionable status, no write and no
  generation advance; editable values remain available for correction.
- Injected `primary_flush` failure returns an actionable failure, never claims
  success, preserves the previous primary and keeps in-memory generation at 1.
  A subsequent save writes generation 2 and reloads it.
- Corrupting the primary while a valid generation-1 backup exists causes a new
  menu to disclose backup recovery, use generation 1 as the next baseline, and
  let the user's Save explicitly accept replacement with generation 2.
- Corrupting the primary in an already loaded menu refuses the save, preserves
  the last usable in-memory generation/name and preserves edited control values.
- Corrupt primary with no backup starts from defaults with an explicit refusal.
  Save does not overwrite the corrupt file and preserves it byte-for-byte.

## Final source SHA-256

```text
c387d45143942dfa3ccb330176e3b1012b8431f4ff8c76217a9db671fb0ad4ac  src/boot/main_menu.gd
9c6df8214e79dd44a4561c63c5b2501762fe56cef70d9f9b16724cd57007a8c9  scenes/main_menu.tscn
6d4b7807a78d84be304ab6696f686ab2964189efe2ea202ee774b78f9d8df445  tools/menu_save_lab/README.md
d9b2958aa316d33ec4442f48f624c50df20c444ea942f75cf4ce03c9919ef71d  tools/menu_save_lab/menu_profile_checks.gd
040906869ef3b35b420263a6ebdf8555893c7aa70e74da1c20ff65ec5d4e86c8  tools/menu_save_lab/run_validation.sh
```

## Profile serialization hardening rerun (2026-12-03)

After canonical sorting, numeric volume normalization and pre-decode size limits
were added to `ProfileStore`, the full menu-save lab was rerun on the shared
checkout with the pinned-version macOS engine:

```sh
tools/menu_save_lab/run_validation.sh \
  --godot /opt/homebrew/bin/godot \
  --lock work/agents/26d0b056-2aa7-4da9-954c-d10b976d79ab/menu-save.lock \
  --log work/agents/26d0b056-2aa7-4da9-954c-d10b976d79ab/menu-save-validator.log
```

Result: exit **0**, 34 checks, 0 failed; deliberate failure exited 1; PASS.
The menu behavior and original source hashes above are unchanged. The updated
store and its 108-check save-lab results are recorded in
`docs/evidence/profile-save-roundtrip-20261202.md`. The canonical generation-1
profile now has SHA-256
`346dcb224e46b01faa93683b81f5608672a0dd8354db9592fefab70556bd7048`
(222 bytes including its newline).

## Limits

- Headless geometry is not physical-display or visual verification at 150%.
  Full CI and export were not run by this worker.
- An additional regression command,
  `tools/practice_flow_lab/run_practice_flow_lab.sh --log work/agents/510f6518-97d8-4636-9fbf-5c3da47d7b1d/practice-flow-regression.log`,
  exited 1 because that read-only lab stages `src/` and `scenes/` but not
  `assets/`. Its logs report the committed font as missing in the staged project,
  followed by failure to hand off to the menu. The new lab stages `assets/` and
  passes. This worker did not modify the existing practice-flow lab.
- Atomic persistence inherits the committed store's limits: one writer, no
  process-crash/power-loss durability claim, no Windows rename test, no symlink
  adversary or multi-device test.
- The lab checks Practice/Quit control presence but does not enter the practice
  scene or terminate a GUI process through Quit.
- Profile corruption diagnostics are shown verbatim in the status label; this is
  an intentional bounded diagnostic, not a polished error dialog.
- No join/select/race/results/rematch flow, M6.4 acknowledgement system,
  gameplay readiness, platform release or milestone acceptance is claimed.

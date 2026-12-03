# Main menu visual proof and layout repair, 2026-12-03

## Scope and result

The read-only proof by job `127d1370-f6c7-4ef6-91f2-4358ef2e8bae` rendered the
real `scenes/main_menu.tscn` at source SHA
`ceb2565ba7cf5a5d5af50b2c3b26537e4d7e1a71` and found two confirmed geometry
defects:

- at 150% UI scale the centered panel was 588 output px tall, so Title and Quit
  extended outside the 540 px capture;
- `DisplayName` had 70 px of content width but `Racer One`/`Racer Two` needed
  96/100 px, so the loaded/default value was visibly truncated.

The original defect artifacts remain under
`work/agents/127d1370-f6c7-4ef6-91f2-4358ef2e8bae/` with the report at
`menu-visual-proof-first.json`:

| Original capture | SHA-256 |
| --- | --- |
| `menu-visual-proof/main-menu-default-100.png` | `5cb80ec8f4623bb158eb4dd78e6d99cb1140c41426412c3f12e2766612792660` |
| `menu-visual-proof/main-menu-default-150.png` | `a97032ffac73d1aea0c3deaaf5f9d649cadd8868d1d15d93773d6c7e806258d3` |
| `menu-visual-proof/main-menu-loaded-100.png` | `aea52742d9e9a8f0e2a8fc5aceb03ac5d58f47eee7aa54876382a83c34efb6df` |
| `menu-visual-proof/main-menu-loaded-150.png` | `5f58a5d09bfc7189c5264edaa8e6c13052beb2cbe14668534f9c4dd0e559586a` |

This repair changed the scene layout only; `src/boot/main_menu.gd` is
unchanged. It adds the persistent pinned-graphical lab under
`tools/menu_visual_lab/`. The repaired scene renders all four representative
states without viewport clipping, sibling overlap, undersized controls,
LineEdit text overflow or missing glyphs. This is layout evidence, not M5
acceptance or visual approval.

## Root cause and repair

The old panel was 392 logical px tall in the default state (372 loaded) because
the default font was 18 px, the title was 32 px, the panel/settings separations
were 8/6 px, and the status labels wrapped at the 291 px panel width. At the
150% proof's 640x360 logical viewport that height exceeded 360 px. The empty
`Actions` column also competed with `Settings` for horizontal space, and
`NameLabel`/`DisplayName` split `NameRow` equally, leaving only 70 px of
LineEdit content width.

The scene now:

- uses a 540 logical px minimum panel width, 16 px default font, 28 px title,
  14 px status text, and 4 px panel/settings separations;
- removes the empty `Actions` column so `Settings` uses the full content width;
- gives `NameLabel` a 120 px minimum and `DisplayName` a 180 px minimum, with
  both expanding in the 540 px row (260 px available content at both scales).

All unique node names used by `main_menu.gd`, the `Center/Panel/Title`,
`Center/Panel/PracticeButton` and `Center/Panel/QuitButton` paths used by other
labs, profile load/save behavior, and the committed font/fallback policy are
unchanged.

## Environment and exact commands

- Host: macOS 27.0.1, arm64.
- Engine:
  `work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot`
- Engine SHA-256: `c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf`
- Version: `4.7.2.stable.official.ed1daf0bf`
- Renderer: `gl_compatibility`, logged as OpenGL API 4.1 Metal through
  Compatibility on Apple M4 Max.
- Base Git HEAD for the run: `acb3507563705486e2aff8e4670ab61769ca5bcd`.
  The layout fix is in the working tree, so the JSON `source_sha` is the base
  commit and `source_sha256` are the actual working-tree file hashes.

```sh
tools/menu_visual_lab/run_menu_visual_lab.sh \
  --log work/agents/c128c85a-4b52-4e21-b73c-b2d88d2d3f98/menu-visual-lab.log

tools/menu_save_lab/run_validation.sh \
  --log work/agents/c128c85a-4b52-4e21-b73c-b2d88d2d3f98/menu-save-lab.log

tools/practice_flow_lab/run_practice_flow_lab.sh \
  --log work/agents/c128c85a-4b52-4e21-b73c-b2d88d2d3f98/practice-flow-lab.log

tools/smoke/run_boot_smoke.sh \
  --log work/agents/c128c85a-4b52-4e21-b73c-b2d88d2d3f98/boot-smoke.log
```

The visual runner staged a private copy excluding `.git`, `.godot` and `work`,
used private `HOME`/`TMPDIR`/XDG directories, checked the pinned engine, imported
headlessly, and ran the pass and deliberate-failure cases with the graphical
engine. Every engine call was serialized on the coordinator Godot lock with
`lockf` and bounded by a 120-second timeout.

## Pass result and geometry

The actual scene was instantiated under a private `SubViewport`; its public
`_ready()` loaded the default or a valid generation 7 profile. Four 960x540 PNGs
and `work/agents/menu-visual-lab/proof/menu-visual-lab.json` were written.

| Capture | Path | SHA-256 |
| --- | --- | --- |
| Default, 100% | `work/agents/menu-visual-lab/proof/main-menu-default-100.png` | `40191ff6db9b14e9569317acfac9a0e969495271f93f849c91cd530c71704a76` |
| Default, 150% | `work/agents/menu-visual-lab/proof/main-menu-default-150.png` | `d23b3c8fe5fb91b7b0fbbdf22debf6642c43bd140f0e11d34dec90dcfda0f59a` |
| Loaded, 100% | `work/agents/menu-visual-lab/proof/main-menu-loaded-100.png` | `d7d49460e395ebd3d746c3ce20858fe968d83f9ae621ca080b1f598e91124316` |
| Loaded, 150% | `work/agents/menu-visual-lab/proof/main-menu-loaded-150.png` | `3b42ec99b50b8634dcb3f901eac1f4615162b824e9fc2f0176ea32e373fb9cd4` |

All four captures reported zero viewport clipping, zero sibling overlaps, zero
undersized controls, zero text overflow and zero missing glyphs. The panel rects
were:

| State/scale | Panel rect `[x, y, width, height, end_x, end_y]` |
| --- | --- |
| Default 100% | `[210, 122, 540, 295, 750, 417]` |
| Default 150% | `[75, 48, 810, 442.5, 885, 490.5]` |
| Loaded 100% | `[210, 122, 540, 295, 750, 417]` |
| Loaded 150% | `[75, 48, 810, 442.5, 885, 490.5]` |

The 150% rect is in output pixels; the logical panel is 540x295, the same as at
100%. `DisplayName` had 260 px of available content width at both scales, while
`Racer One` measured 86 px and `Racer Two` measured 89 px, so both fit. The
default and loaded `ProfileStatus` messages each fit one line at the 540 px
panel width, so both states have the same 295 logical px height. The committed
`assets/fonts/roadstorm_ui.ttf` remained the menu Theme font, with system
fallback disabled and an empty fallback list.

## Deliberate failure proof

The runner also ran the same script with `--expect-failure`. That mode shrinks
`DisplayName` to 40 px with `SIZE_SHRINK_BEGIN` before inspection. All four
captures then reported `text_overflow` (for example `Racer One` at 86 px against
61.4375 px available), the report status was `defect`, and the process exited
nonzero. The runner required that injected `display_name_shrink` evidence and
reported `[menu-visual-lab] PASS` for both cases. Deliberate-failure captures
are under `work/agents/menu-visual-lab/deliberate-failure/` and are not visual
evidence for the repaired layout. Their SHA-256 values are:

- `main-menu-default-100.png`: `f540abe430e2d03d486b1530458a4cfd251d6dc5c516997ff195c90a6ef1a009`
- `main-menu-default-150.png`: `f32c7d34a0bb5b2fb910fbae141f66c1579e163ca959186382c9a8b630d8395f`
- `main-menu-loaded-100.png`: `75416d22923ee087b71cc5afde9c55e893ce6f48be1b1f740c56c57c9849a494`
- `main-menu-loaded-150.png`: `482fd61aa30bd2f1b0f7b8f2a72a425f4e38b6d8bb896e6452da046febafc344`

## Regression reruns

| Check | Result |
| --- | --- |
| `tools/menu_save_lab/run_validation.sh` | `MENU_PROFILE_SUMMARY {"checks":34,"checks_failed":0,"failures":[],"pass":true}`; deliberate failure exited 1; PASS |
| `tools/practice_flow_lab/run_practice_flow_lab.sh` | `CHECKS_TOTAL=42 CHECKS_FAILED=0`, two practice cycles; deliberate failure exited nonzero; PASS |
| `tools/smoke/run_boot_smoke.sh` | PASS, boot handed off to menu and loaded the practice scene |

## Source SHA-256

```text
9c6df8214e79dd44a4561c63c5b2501762fe56cef70d9f9b16724cd57007a8c9  scenes/main_menu.tscn
c387d45143942dfa3ccb330176e3b1012b8431f4ff8c76217a9db671fb0ad4ac  src/boot/main_menu.gd
e95ad1ff70259740356222ac082c71889934ccdfd3999e94524131a504163567  src/save/profile_store.gd
dfcd9b5a2e11555b520f06ca3929c68d982aa960d116aef422971e062f8287bf  assets/fonts/roadstorm_ui.ttf
9b8e21d3964211c5d412af0824e8688e9762356c40aa3b8bf0be2900d467db2a  tools/menu_visual_lab/menu_visual_lab.gd
8d25d8d6f994453cded45fc3e57235f9be485d0ba9de4c61fdb7adb3abd654ea  tools/menu_visual_lab/run_menu_visual_lab.sh
a043a149189f9dd3dadb930b1e41b22cbdd0c3c2a84de579e51c76c8fb62703a  tools/menu_visual_lab/README.md
```

### Coordinator image review

The coordinator inspected the repaired default 150% and loaded 100% captures.
The title, settings, Save, Practice and Quit controls are fully inside the
frame, the panel is compact without visible overlap, and `Racer One`/`Racer Two`
are shown in full. This is a limited static review of the supplied captures,
not physical-display, interaction, contrast, localization or accessibility
approval.

## Open limits

- Images were inspected as static PNGs, not on a physical 150% display or in a
  launched exported application.
- No keyboard traversal, focus indicator, controller navigation, hover, pressed
  state, text-entry interaction, animation or split-screen capture was
  exercised.
- Contrast ratios, target sizes, screen-reader labels/order, OS accessibility
  settings and color-blind presentation were not evaluated.
- Representative names fit, but names up to the 32-character maximum can still
  require horizontal scrolling in the LineEdit.
- Only the default and loaded status messages were captured. Longer dynamic
  error/recovery messages can wrap and grow the panel beyond these measurements.
- Localization, long translated copy and other viewport sizes were not covered.
- The visual lab uses an isolated `SubViewport` scale transform, not a launched
  exported application or physical window scaling.
- Full CI and export were not run by this worker.
- No M5 acceptance, gameplay readiness or release-readiness claim is made.

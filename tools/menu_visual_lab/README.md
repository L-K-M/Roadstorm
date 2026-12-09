# Main-menu visual lab

Pinned-graphical-Godot proof for the actual `scenes/main_menu.tscn`. The lab
instantiates the real scene under a private `SubViewport`, so the menu's public
`_ready()` profile load path runs unchanged, and renders four static captures:

| State | UI scale | Logical viewport |
| --- | --- | --- |
| Default (no saved profile) | 100% | 960x540 |
| Default (no saved profile) | 150% | 640x360 under a 1.5 transform |
| Loaded generation 7 profile | 100% | 960x540 |
| Loaded generation 7 profile | 150% | 640x360 under a 1.5 transform |

The lab captures a 960x540 output. The 150% case uses the
same `canvas_items`-style logical viewport as a 960x540 window at 150% UI
scale, so it exercises the tighter layout the menu must survive.

## Checks

For every capture the lab records and reports:

- viewport clipping against the 960x540 output, allowing vertically scrolled panel content only within the reachable scrollbar range;
- visible sibling `Control` intersections;
- undersized controls (`size` below `get_combined_minimum_size()`);
- `LineEdit` text fit for the displayed value and the representative names
  `Racer One` and `Racer Two`, measured in local pre-transform units against
  the theme style's available content width;
- committed-font glyph coverage for Label/Button/LineEdit text and the
  representative names;
- the committed `assets/fonts/roadstorm_ui.ttf` remains the menu Theme font,
  has system fallback disabled, and has no fallback fonts.

The script writes four PNGs and `menu-visual-lab.json` (engine, renderer,
source and image hashes, geometry per capture, limitations) to the output
directory. It exits 0 only when every capture passes.

## Deliberate failure proof

`--expect-failure` shrinks `DisplayName` before inspection. The text-fit check
must then report `text_overflow` and the process must exit nonzero. The runner
runs both cases and requires the pass case to report `"status":"pass"` with four
captures, and the failure case to exit nonzero with the injected
`display_name_shrink` defect and `text_overflow` evidence in its report.

## Run

From the repository root, with the pinned Godot 4.7.2 binary:

```sh
tools/menu_visual_lab/run_menu_visual_lab.sh \
  --log work/agents/<job-id>/menu-visual-lab.log
```

The runner stages a private copy (excluding `.git`, `.godot` and `work`),
imports it headless, and runs the pass and failure cases with the graphical
engine. It uses private `HOME`/`TMPDIR`/XDG directories under its scratch
directory, serializes every engine call on the coordinator Godot lock with
`lockf`, and bounds each call with `timeout` (capped at 120 seconds). Captures
persist under `work/agents/menu-visual-lab/proof/` and
`work/agents/menu-visual-lab/deliberate-failure/` by default.

Options: `--project DIR`, `--godot BIN`, `--timeout SECONDS` (1..120),
`--lock FILE`, `--log FILE`, `--output-dir DIR`, `--keep-scratch`. Environment
equivalents are `ROADSTORM_GODOT`, `ROADSTORM_TEST_TIMEOUT`,
`ROADSTORM_GODOT_LOCK` and `KEEP_SCRATCH=1`.

Exit codes: 0 both cases passed, 1 a case failed or output was invalid,
2 unsafe inputs or an unusable engine.

## Limits

- Static default/loaded states only; no hover, focus, keyboard/controller
  traversal, text-entry interaction, animation or split-screen capture.
- The geometry checks cover the listed structural conditions, not all possible
  truncation, contrast, target-size, localization or accessibility behavior.
- Rendering is isolated `SubViewport` output, not a launched exported
  application or a physical 150% display check.
- Images are visual review inputs, not visual approval.
- No M5 acceptance claim.

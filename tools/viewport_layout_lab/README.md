# Viewport layout and HUD overlay laboratory

`src/presentation/viewport_layout.gd` is a pure, deterministic `RefCounted`
that turns a window size and a local player count into the rects used to place
one shared world's `SubViewport`s, plus the per-viewport HUD overlay anchors.
This directory contains its headless Godot 4.7.2 validation entry point and
bounded isolated runner. It is the M3.2 layout/anchor slice, not an integrated
split-screen scene and not a rendering or device verification.

## Files

| Path | Role |
| --- | --- |
| `src/presentation/viewport_layout.gd` | owned component: one-to-four-player split layouts, spare quadrant, minimum-size rule, HUD overlay anchors and effective scale |
| `tools/viewport_layout_lab/validate_viewport_layout.gd` | headless `SceneTree` validation entry point |
| `tools/viewport_layout_lab/run_viewport_layout_lab.sh` | pinned-engine wrapper that stages an isolated copy, imports, bounds every Godot run, and runs the pass plus deliberate-failure cases |

## Layout rules

Player slots are numbered 0..3 and receive grid cells in reading order
(left-to-right, then top-to-bottom). A square window counts as landscape.

| Players | Landscape (`width >= height`) | Portrait |
| --- | --- | --- |
| 1 | full window | full window |
| 2 | side by side (left, right) | stacked (top, bottom) |
| 3 | 2x2 grid, bottom-right cell is the nonrendered spare | 2x2 grid, bottom-right spare |
| 4 | 2x2 grid | 2x2 grid |

Cell sizes are whole pixels; an odd remainder goes to the last cell in each
axis, so the cells always tile the window with no gap or overlap. Every
rendered cell is at least `MIN_VIEWPORT_SIZE` (480x270, a quarter of the
960x540 authored HUD panel). A window that cannot give every rendered cell
that size is refused as `WINDOW_TOO_SMALL`; the spare quadrant is nonrendered
but shares the grid cell size. 480x270 is the smallest window for which a
150% HUD request still fits with an effective scale of at least 1.27, so speed
numerals stay above 51 px and essential labels above 25 px.

The layout uses the full window pixel area. This matches the project's
`canvas_items` stretch mode with the `expand` aspect
(`display/window/stretch/mode`, `display/window/stretch/aspect`): there is no
letterbox inset, and the caller passes the actual window size. The component
does not read `ProjectSettings` or `DisplayServer`.

## HUD anchors and scale

The authored HUD base is the provisional `SpeedHud` layout: a 960x540 panel
with a 360x172 contents rect inset by 16 px. The requested `hud_scale` is
clamped to the documented accessibility range 1.0..1.5 and then to the
viewport fit limit, so the panel always stays inside every viewport.
`Plan.hud_scale` reports the effective scale actually used.

`Plan.hud_safe_area` is the viewport-relative panel rect at that scale; at 150%
in a 960x540 viewport it is exactly `HUD_SAFE_AREA_150`, `Rect2(24, 24, 540,
258)`. `Plan.hud_anchors` are the per-viewport top-left panel positions and
`Plan.hud_rects` the matching global rects. At 1920x1080 with four players each
cell is 960x540, so a 150% request yields four 540x258 panels at the documented
safe area, with 60 px speed numerals and 30 px essential labels.

## Refusals

`layout()` always returns a `Plan`. `Plan.is_ok()` is false and `Plan.refusal`
names the reason for an invalid window size, a player count outside 1..4, an
invalid HUD scale, or a window too small to meet the minimum. A refused plan
carries no viewports or anchors. `ViewportLayout.refusal_name()` exposes
stable snake-case names.

## Run

From the repository root, with the pinned Godot 4.7.2 binary on `PATH` (or
`--godot`/`$GODOT_BIN`):

```sh
mkdir -p work/agents/<job-id>/logs
tools/viewport_layout_lab/run_viewport_layout_lab.sh \
    --godot godot \
    --log work/agents/<job-id>/logs/viewport-layout-lab.log \
    --timeout 120
```

The runner checks the engine against `tools/toolchain/pin/engine.txt`, stages a
fresh private copy (project settings, `src/`, `scenes/`, this tool and the pin)
under the ignored `work/agents` tree, redirects `HOME`/`TMPDIR`/XDG caches into
scratch, serializes every engine call on
`work/agents/coordinator/godot-test.lock` with `/usr/bin/lockf`, and bounds each
call with `timeout -k 5`. It runs:

1. `godot --headless --path <private> --import`;
2. the validator pass case (exit 0, `CHECKS_FAILED=0`);
3. the same script with `-- --expect-failure` (nonzero exit, `CHECKS_FAILED>0`).

It also works from a plain source archive: extract a `tar` of the tree that
excludes `.git`, `.godot`, `work` and Python caches, then pass `--project
<archive-root>`. Without a coordinator directory the runner takes a private
lock inside its own scratch instead of writing to a shared path.

Exit code 0 means both cases passed; 1 means a check failed or the output was
invalid; 2 means unsafe inputs or an unpinned engine. The validator prints one
machine-readable `VIEWPORT_LAYOUT_RESULT <json>` line per run and
`CHECKS_TOTAL=<n> CHECKS_FAILED=<n>`.

## Checks

The validator covers structure and refusal names; the project stretch/expand
policy and 1920x1080 base window; exact rects for one, two, three and four
players at 1920x1080 and 1080x1920; the three-player spare quadrant and tiling
invariants for odd window sizes; the minimum-size boundary and one-pixel
refusals; invalid window/count/scale refusals; per-viewport HUD anchors, the
effective scale and the 150% safe area; the four-view readability assertion at
1920x1080 and 150%; and deterministic snapshots across repeated calls and fresh
instances.

## Scope limits

- Headless dummy display/audio drivers: no rendering, pixel, contrast or
  visual readability measurement.
- No `SubViewport`, `Camera3D` or scene wiring; the caller attaches the rects.
- No rear-view reorientation, held-input or device/controller verification.
- HUD sizes mirror the provisional `SpeedHud` authored values; visual/contrast
  review is separate.
- No M3.2 or M3 acceptance claim; the coordinator integrates and judges the
  slice.

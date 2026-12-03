# Race minimap laboratory (J31, M5.5 slice)

`src/presentation/race_minimap.gd` is a presentation-only `RaceMinimap`
`Control`, instanced through `scenes/ui/race_minimap.tscn`. It draws a
top-down course from `CourseProgress` samples with shaped, numbered car
markers. This directory holds its headless validator, a graphical render
proof and a bounded isolated runner. The widget is not wired into RaceWorld
(J32) or split-screen (J47), and no M5.5 acceptance is claimed.

## Files

| Path | Role |
| --- | --- |
| `src/presentation/race_minimap.gd` | the widget: course fit, station/world mapping, markers, number tags, start/finish tick, HUD scale, label modes |
| `scenes/ui/race_minimap.tscn` | standalone scene: one `Control` root with the widget script |
| `tools/minimap_lab/minimap_lab_support.gd` | Riviera fixture (RaceWorld pipeline and gate options), `ViewportLayout` case rects, scenarios, the shared Control-rect checks, and the stepped-race digest harness |
| `tools/minimap_lab/validate_minimap_lab.gd` | headless `SceneTree` validator; `--expect-failure` adds the injected-defect probe |
| `tools/minimap_lab/render_minimap_proof.gd` | graphical capture of the four layout cases with pixel checks |
| `tools/minimap_lab/run_minimap_lab.sh` | pinned-engine runner: stage, import, pass case, probe, optional render |

## Widget API

```gdscript
var minimap := preload("res://scenes/ui/race_minimap.tscn").instantiate() as RaceMinimap
minimap.set_hud_scale(1.5)                                # 1.0 .. 1.5
minimap.set_label_mode(RaceMinimap.LabelMode.STANDINGS)   # or COMPACT (default)
minimap.set_course(progress.progress_samples)            # CourseProgress samples
minimap.update([
    {"participant_id": "p1", "station_m": 812.0, "is_human": true, "slot": 0, "position_rank": 3},
    {"participant_id": "ai.4", "world_position": Vector3(10, 0, -40), "is_human": false, "slot": -1, "position_rank": 1},
])
```

Each car record needs `participant_id`, exactly one of `station_m` or
`world_position`, `is_human`, `slot` (`0..3` for a local player, `-1`
otherwise) and `position_rank` (`1..8`, unique). Unknown keys are refused.
Every setter validates first and returns false with `get_last_error()` on
refusal, leaving the display unchanged. `snapshot()` returns the layout as
plain data. Static helpers `slot_shape()`, `slot_color()`, `marker_polygon()`
and `ordinal()` let panel player markers reuse the same identity.

Markers: P1 circle, P2 square, P3 triangle, P4 diamond, each in its slot
color with a dark halo and white outline; other cars are small grey dots; the
leader (rank 1) has a white ring. `COMPACT` tags players `P1`..`P4` and the
leader `1st`. `STANDINGS` tags every car with its position (`P1 3rd`, `5th`).
Tags are 20 px at 100% and scale with the HUD. They use the inherited theme
font, so the integrator picks the typeface.

## Cases

All four cases use real Riviera Run samples (8 m spacing and the 80 m
authored gate stations RaceWorld uses) and 1080p `ViewportLayout` rects:

| Case | Rect source | Widget rect | Mode | Players |
| --- | --- | --- | --- | --- |
| `panel_100` | four-player slot 0 (960x540) | 240x160 bottom-right, 16 px margin | compact | 4, P2 leads |
| `panel_150` | same, 150% | 360x240 bottom-right, 24 px margin | compact | 4, P2 leads |
| `spare_100` | three-player spare quadrant (960x540) | quadrant minus 16 px margin | standings | 3, other car leads |
| `spare_150` | same, 150% | quadrant minus 24 px margin | standings | 3, other car leads |

For every case the shared checks assert the following from live Control
rects. The widget stays inside its panel and clear of the `SpeedHud` safe
area at the same scale. Every visible tag has a font of at least 20 px and
exactly `20 x scale`, lies inside the widget and the panel, is at least its
minimum size and is never clipped, wrapped or trimmed. Tag texts match an
independent oracle, tags are disjoint and none covers a marker body, and each
tag sits next to its own marker. Every marker and the start tick lie inside
the widget. Slot shapes match the slot oracle and differ from each other.

## Other checks

- Scene contract: the tag pool, ignored mouse input and compact by default.
- `set_course`: closed or open from sample roles, values copied, and atomic
  refusal of bad input.
- Mapping: station versus world position, closed wrap, interpolation,
  open-route extrapolation at both ends, orientation (+X right, -Z up) and a
  tight uniform fit.
- `update`: 27 malformed inputs refused atomically.
- Scale and label-mode refusals, leader rules (no rank 1 means no leader) and
  ordinals.
- Determinism and no node churn over 120 updates.
- Simulation digests: three Riviera races of 900 ticks each, stepped like
  RaceWorld. One feeds the widget after every tick and two do not. The exact
  (`var_to_bytes`) and canonical (`RaceSimulation.digest`) digests of
  telemetry, race state and car runtime must match. The progress digest must
  be unchanged.

The render proof re-runs the rect checks under the real renderer. It checks
that the track is drawn and that each pair of player markers has a
slot-colored pixel mask with IoU below 0.9.

## Run

```sh
mkdir -p work/agents/<job-id>
tools/minimap_lab/run_minimap_lab.sh \
    --log work/agents/<job-id>/minimap-lab.log \
    --render-dir work/agents/<job-id>/minimap-proof
```

The runner checks the engine against `tools/toolchain/pin/engine.txt`, stages
a private copy under `work/agents/`, and imports it. It then runs the pass
case and the `--expect-failure` probe and, with `--render-dir`, the
graphical proof. It uses private HOME/TMPDIR/XDG directories and waits on the
shared Godot lock. Every engine call is bounded (`--timeout`, default 300 s,
maximum 900 s; `--lock-wait`, default 900 s). It fails on engine error lines
and on any warning that names minimap code.

The probe must exit nonzero while `MAIN_CHECKS_FAILED=0`. It builds a 28x20
widget and gives one tag a 12 px font, and it must trip the
`label_within_widget` and `label_font_size_min` detectors. Exit codes are 0
for pass, 1 for a failed case, 2 for unsafe input or an unusable engine and
143 for cancellation.

## Scope limits

- Headless checks run on the dummy renderer. The render proof gives static
  pixels for representative states only and is not visual approval.
- The lab uses the theme default font, not `assets/fonts/roadstorm_ui.ttf`,
  because J13 is repairing that font. J32 chooses the integrated font.
- Not covered: RaceWorld or split-screen wiring, a standings list, emphasis
  of the panel owner's marker, localization tables, high-contrast settings,
  performance, and readability for real players.

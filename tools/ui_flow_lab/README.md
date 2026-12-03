# UI flow lab

Focused deterministic checks for the playable graybox Practice vertical slice.
The runner stages a private project copy, imports it with the pinned engine,
runs the positive lab, then requires the deliberate failure proof to exit
nonzero. It never writes the shared `.godot/` cache. The staged project
includes `content/cars/` because Practice validates and selects catalog starters.

```sh
tools/ui_flow_lab/run.sh --log work/agents/<job>/ui-flow-lab.log
```

The 115 positive checks cover the committed GameFlow refusals, real menu ->
join -> select -> ready -> DriveLab -> results -> rematch navigation, measured
DriveLab motion, pause/resume, restart as abandon plus a fresh legal attempt,
abandon/cancel without results, stale and duplicate result controls, corrupt-profile Join refusal, exact catalog-starter restart/Rematch identity, one visible Practice entry, menu-car propagation to DriveLab metadata, non-rewarding Practice results, ordinary-entry tutorial clearing, tutorial
skip/replay/unmeasured reset status, and 100/125/150 percent UI layout with
system font fallback disabled. Completion uses DriveLab's existing
`course limit reached` halt reason rather than waiting for a full drive.

`render_flow.gd` is a separate real-renderer proof. From an imported isolated
project, run without `--headless`:

```sh
godot --path <project> --script res://tools/ui_flow_lab/render_flow.gd -- \
  --output-dir=res://proof
```

It captures menu, join, select, results and pause at 100/125/150 percent in a
1920x1080 SubViewport rendered directly by the real Compatibility renderer.
The unscaled design resolution is 1920x1080. Each flow scene's root layout uses
`1920x1080 / percent`, then its CanvasLayer is scaled by `1.00/1.25/1.50`.
The game is a Node3D added directly to the SubViewport; every game CanvasLayer,
including DriveLab's HUD and the pause overlay, receives that scale. No Control
holder is scaled, and Camera3D/3D projection are untouched.

The proof checks committed-font glyph coverage for every Label and the aligned
minimum text rectangle of every visible Label against the 1920x1080 capture.
It records representative text rectangles at all three scales and requires both
width and height ratios to match `1.00/1.25/1.50` within `0.01` absolute tolerance.
It also requires 15 captures, exact capture dimensions, three measurements per
representative, and three different game SHA-256 hashes. Missing measurements,
ratio mismatches and duplicate game captures are explicit failures.

The imported isolated-project command used for the recorded evidence is:

```sh
tools/ci/ci.sh --out work/agents/<job>/ci-out import
timeout 90 godot --path work/agents/<job>/ci-out/project-copy \
  --script res://tools/ui_flow_lab/render_flow.gd -- \
  --output-dir="$PWD/work/agents/<job>/render-proof"
```

PNGs and `render-report.json` are render evidence, not visual approval, gameplay
acceptance or a gamepad claim. CanvasLayer zoom changes UI pixel geometry and may
crop or reflow differently from a production Window stretch setting; this proof
does not claim those are identical. It is not audible approval.

Use `--verbose` to retain engine leak details. The runner fails on ObjectDB leak
warnings. On macOS it uses a headless display with CoreAudio; `--audio-driver
Dummy` selects the portable dummy backend. Lab teardown drains both scene frames
and wall-clock audio-server time after production voices have been stopped,
detached and freed. Neither driver choice is audible approval.

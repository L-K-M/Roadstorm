# Four-view rendering budget lab

Bounded native-windowed GL Compatibility capture of eight committed `DriveLab`
cars on the shared committed HandlingLab sweeper, rendered into four
`FourViewRig` panels. It reports process-frame intervals, nearest-rank
p50/p95/p99/max, and each SubViewport's final render statistics summed across
active views. A separate launch captures the one-view control. A third launch
repeats four views with a deliberate zero-millisecond ceiling.

## Run

```sh
tools/four_view_budget_lab/run_four_view_budget_lab.sh \
  --godot /opt/homebrew/bin/godot \
  --out work/agents/8513b580-8677-4557-96d6-28bba9505151/evidence
```

Default live-checkout mode uses read-only `git archive HEAD`, then overlays
`src/presentation/four_view_rig.gd` and this directory. To run an existing
private plain source archive:

```sh
tools/four_view_budget_lab/run_four_view_budget_lab.sh \
  --project /path/to/archive --archive /path/to/archive \
  --godot /opt/homebrew/bin/godot
```

Course mode renders a catalogued course instead of the sweeper. Pass
`--course=<course_id>` after `--` to the windowed entry point:

```sh
godot --path <project> --rendering-method gl_compatibility --resolution 1920x1080 \
  --audio-driver Dummy --script res://tools/four_view_budget_lab/four_view_budget_entry.gd \
  -- --frames=120 --case=four_view --course=course.riviera_run
```

The course is built as RaceWorld builds it (catalog source, 8 m sampling,
RaceWorld gate stations, `instantiate_with_look(..., MULTIMESH)`, environment,
sun, authored landmarks and the `CourseHorizon` ground), with collision bodies
removed. The four cameras
chase car pairs at lap fractions 0, 1/4, 1/2 and 3/4; the one-view control
uses lap fraction 0. The sweeper stays loaded but hidden because DriveLab reads
its straight spec from it. The result's `course` record carries the course id,
scene digest and camera stations. The shell runner does not pass this option.

The runner pins the recorded engine version, creates a private source copy and
HOME/TMPDIR/XDG cache, imports headlessly, and serializes bounded engine calls
on the coordinator lock (or a private lock in an archive with no coordinator).
The headless entry point reports `real_renderer:false` and does not measure
anything. The structural one/three/four-player rig check also runs headlessly,
returns before a rendered frame, and proves the three-player spare quadrant is
not rendered.

`--timeout` bounds each engine call (default 120 seconds). `--keep-scratch`
keeps the private stage for diagnosis. `--out` retains `four_view.log`,
`one_view.log`, `probe.log`, `rig.log` and `import.log`.

## Measurement and budgets

`docs/BENCHMARKS.md` specifies four 960x540 panels at 100% 3D scale and summed
submissions, but at this revision it contains no numeric draw, triangle or
frame-time rendering budget. The result therefore labels its thresholds
`provisional:true` and `committed_numeric_render_budget_exists:false`:

- p99 and max frame interval <= 1000/60 ms;
- at most 1,000 draw calls and 1,000,000 triangle submissions per active view.

These diagnostic ceilings are not an M3.5 freeze. Exceeding them does not
invalidate a real measurement; `provisional_budgets_pass` records the outcome
separately from structural harness validity. The deliberate probe must report
`failure_probe.requested:true`, `pass:false`, and a nonzero process exit. The
validator rejects missing/nonfinite samples, incorrect panel sizes, duplicate
camera positions, inconsistent sums and acceptance claims.

## Content and limits

- Four divergent chase positions follow stations 54, 61, 68 and 75 m of the
  committed sweeper. Eight DriveLab graybox hulls occupy stations 58..73 m in
  a 2x4 pack. Automatic simulation and per-car audio are disabled.
- The shared world is a graybox route, not the finished Riviera scenery,
  production car models, pooled debris, sparks or final HUD composition.
- Frame intervals use `Time.get_ticks_usec()` between `process_frame` signals,
  after 30 warmup frames, for 120 measured frames. They include host scheduling
  and presentation pacing; no engine frame cap is imposed and VSync is recorded.
- Render counters are per-view final-frame visible-object draw calls and
  primitives. Repeated submissions count once per active view. GPU timing,
  overdraw, separate shadow work and memory are not available through this
  Compatibility surface.
- The native macOS window was reported as 1920x928 despite the requested
  1920x1080 outer resolution. The four measured render targets are still
  exactly 960x540 at scale 1.0; final panel presentation is not claimed to be a
  full-height native 1080p window on this display.
- This is not a warm-up-lap/three-timed-lap capture and cannot establish the
  worst production scene. It makes no M3.4/M3.5 acceptance, audio mix,
  controller verification or rendering-budget freeze claim.

## RaceWorld four-view budget (PLAN M3.5)

The sections above describe the original DriveLab capture. The frozen M3.5
budget is measured on the real split-screen race instead:
`race_world_budget_entry.gd` builds `scenes/race.tscn` as a local exhibition
with four gamepad seats (four humans, four AI) or one seat (the one-view
control), so course scenery, landmarks, horizon, Riviera's spectacles, the
per-seat HUDs, the shared audio mix and the music are all present. The record
is [`docs/evidence/four-view-budget-20261206.md`](../../docs/evidence/four-view-budget-20261206.md).

```sh
godot --path <imported copy> --rendering-method gl_compatibility --fullscreen \
  --audio-driver Dummy --disable-vsync \
  --script res://tools/four_view_budget_lab/race_world_budget_entry.gd -- \
  --courses=all --layout=four_view --output-dir=<dir> \
  --ceilings=res://tools/four_view_budget_lab/budget_ceilings.json
```

`--fullscreen` on a 1920x1080 display gives the four 960x540 panels that
docs/BENCHMARKS.md specifies. A smaller window still works, but RaceWorld
lays its panels out on the window's visible rectangle (on this Mac a
1920x928 window gave 1117x540 panels).

Seats are driven by `RaceWorldBudgetAutopilot`: each seat's own
ClassicPlanner steering and handbrake with full throttle, sent as raw gamepad
frames through `LocalRaceControls`, with seat `k` starting `k * 600` ticks
after GO so the four views are spread around the lap, and the layout's
rear-view panels holding the rear view for 3 s of every 20 s. The run ends
when every seat has driven its lap; a lap run passes only if the race's seat
map holds exactly the layout's seats, every seat completed its lap (not at
`--max-ticks`, the race's end or a DNF) and at most two samples lack a
shadowless partner. Nothing reads a clock or random source, so
a tick replays to the same state.

Layouts (`--layout`, `RaceWorldBudgetLab.LAYOUTS`):

| Layout | Seats | Cameras (panel order) | Rear-view panel indices |
|---|---|---|---|
| `four_view` | 4 | roster default (chase) | 2 |
| `four_view_alt` | 4 | near_chase, hood, chase, chase | 0, 3 |
| `one_view` | 1 | roster default (chase) | none |

`--players=4` and `--players=1` are shorthand for `four_view` and `one_view`.

Modes and options (see the entry script header for all of them):

- `--mode=lap` (default) with `--tpf=N` (default 3) advances N ticks per step,
  draws that exact tick with the sun's shadows, then draws it again without
  them (`--shadows=paired`). Godot 4.7.2's Compatibility renderer counts the
  directional shadow passes' draw calls under VISIBLE and only their
  primitives under SHADOW, so the main-pass draws and triangles are read from
  the shadowless frame and the shadow draws are the difference; the shadow
  frame's visible triangles are kept as `triangles_with_shadows`. `--tpf=0`
  runs at real pace, one tick per engine physics step, shadows on, unpaired.
- `--mode=scene --scene-tick=T` replays to tick T, freezes the simulation,
  times `--frames` frames with shadows and as many without, saves panel and
  window PNGs, and draws Godot's overdraw debug view for an uncalibrated
  overdraw indicator.
- `--camera-modes` and `--rear-seats` override the layout's views for
  experiments; a ceiling check refuses them unless they match the layout.

Each course writes `<course>_<mode>_<layout>_<shadows>_result.json` and a
per-frame `..._frames.jsonl` under `--output-dir`, and prints a
`RACE_WORLD_BUDGET_COURSE` line; the run ends with `RACE_WORLD_BUDGET_RESULT`.
Results carry per-view and summed draws, triangles and objects, shadow draws
and triangles, HUD canvas draws, root-window draws, the worst frame of each
metric with its tick and camera poses, frame intervals, per-view render CPU
time, process RSS samples, Godot memory monitors, audio voices, load times, each
seat's lap completion, the run settings (`settings.run`) and a scene
inventory. GPU timers are not available in Compatibility.

If the window loses focus, RaceWorld pauses the local race. The lab then
resumes it as a player would (focus back to the session, resume, one neutral
controls sample without a simulation step) and lists the tick in
`race.focus_resume_ticks`. If macOS stops drawing the window (another
application's window took the screen and the fullscreen Space stayed hidden),
the lab waits instead of stepping past undrawn states (also before a
capture or the overdraw probe), asks for its window back every 20 s
(`race.window_reclaims`), leaves the first interval after the gap untimed,
and fails after 120 s.

### Frozen ceilings and checks

`budget_ceilings.json` holds the frozen ceilings: per layout, the run
settings they were measured with (`run`), the panel size and, per course, the
highest value each checked metric may reach in a lap; also the design caps
from docs/TECHNICAL_DESIGN.md, the renderer they apply to and a content
inventory. Two checks read it:

- `race_world_budget_ceilings.gd`, used by the windowed entry with
  `--ceilings=...`, judges one whole layout and fails closed. Before anything
  is built, the planned run settings must equal the layout's `run` block:
  `--mode=scene`, `--shadows=on|off`, `--shadow-splits`, another `--tpf` or
  `--max-ticks`, or cameras and rear-view panels other than the layout's are
  refused with exit 1 (this refusal is also checked headless, in the
  `extended` tier). After the run, the process exits 1 when any course the
  layout freezes was not measured or did not pass (a seat did not complete
  its lap), when a result's run settings, rendering method, panel count or
  panel size differ from the frozen ones (the frozen counts are for 960x540
  panels in four views, so run `--fullscreen` on a 1920x1080 display), when
  a required metric has no ceiling or was not measured, or when a measured lap
  maximum exceeds its ceiling or a design cap. The design caps are constants
  in the checker; the file's copy must agree. The windowed checks need a
  window and a GPU, so their `labs.list` rows are in the `desktop` tier, one
  per layout over all six courses.
- `race_world_budget_inventory_check.gd`, headless (`extended` tier): the
  dummy renderer counts nothing, so it builds every course's four-player
  RaceWorld and compares content counts (triangles, shadow-caster triangles,
  draw units, instances, hidden or not) with the frozen inventory plus its
  growth tolerance, and checks the per-view duplication guards: one
  WorldEnvironment, one sun, one camera and one SubViewport per panel, no 3D
  camera on the root viewport, no transparent or alpha-clipped surface and no
  geometry without countable triangles beyond the frozen counts, and the
  sun's shadow settings the budget was measured with. Transparency is
  classified by the renderer's own rules (ALPHA use without a scissor or hash
  threshold, screen, depth or normal texture reads, non-mix blending, the
  instance's transparency); the check first verifies the classifier on
  materials with a known pass. `--print` prints the counts for refreezing.
  `budget_ceilings_lowered.json` is the deliberately lowered copy its
  negative control runs against.

Refreezing: after content or renderer changes, rerun the windowed lap sweep
of each layout (`four_view`, `four_view_alt`, `one_view`, every course), take
each layout's new maxima and its `settings.run` block, keep the margin rule of
the evidence record, and refresh the inventory block with `--print`. Do not
raise a ceiling without a measurement.

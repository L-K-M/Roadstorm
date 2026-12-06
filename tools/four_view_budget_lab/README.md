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

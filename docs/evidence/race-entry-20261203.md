# RaceWorld main-menu entry

Date: 2026-12-03
Source base observed: `54ee1f06a6c0f3b50f577900bb4157ba1f0e1e01` (worker changes uncommitted)
Engine: `4.7.2.stable.official.ed1daf0bf`

## Changes

`scenes/main_menu.tscn` now has a unique `RaceGrayboxButton` labeled
**Race Graybox (kinematic)** with a tooltip stating that it is not a finished
race mode. `src/boot/main_menu.gd` connects that button directly to
`res://scenes/race.tscn`. The handler does not write a profile or change profile
state. Join / Practice, Practice, Tutorial, Licenses, Save profile and Quit
remain connected.

Panel vertical separation was reduced from 4 to 0 and the title font from 28 to
24. This keeps the expanded menu inside the existing 640x360 logical viewport
at 150 percent without clipping or sibling overlap.

New tool: `tools/race_entry_lab/**`. Its runner copies the live candidate to a
private project, uses private HOME/TMPDIR/XDG directories, verifies the pinned
engine, serializes bounded Godot calls on the shared test lock, and never
writes the checkout's `.godot` cache. Input hashes are recorded in the ignored
artifact directory. This is a snapshot of live worker files, not a committed
candidate SHA.

## Verification

All commands used:

```sh
tools/race_entry_lab/run_validation.sh \
  --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot
tools/menu_save_lab/run_validation.sh \
  --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --log work/agents/54c43f16-e7a2-4b79-b875-75268f5689fc/menu-save-regression.log
tools/licenses_lab/run_validation.sh \
  --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --output-dir work/agents/54c43f16-e7a2-4b79-b875-75268f5689fc/licenses-regression
tools/practice_flow_lab/run_practice_flow_lab.sh \
  --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --log work/agents/54c43f16-e7a2-4b79-b875-75268f5689fc/practice-regression.log
```

Exact final results:

- Race entry lab: exit 0, `RACE_ENTRY_RESULT` pass true, 29 checks, 0 failures.
  The real menu button signal loads the real race scene. After 180 additional
  deterministic ticks (181 total including one startup tick), ownership was
  one course instance, one simulation, eight cars with eight unique IDs, one
  camera and one current camera, zero collision objects. Course:
  `course.riviera_run` revision `0.1.0`. RaceWorld's own deferred return loaded
  the real menu and retained the race button. Primary and backup sentinel
  profiles retained both content SHA-256
  `6732cc58fa128a220e5e15062c06133ec7a30e8e33c53bc773198e805de01038`
  and modification timestamp `1796280227` before and after the full flow.
- Scene refusal controls: valid `scenes/licenses.tscn` was rejected as a wrong
  RaceWorld root; `scenes/does-not-exist-race-entry-control.tscn` was rejected
  as missing. Both checks passed in the same 28-check run.
- Real Compatibility renderer: exit 0, `RACE_ENTRY_RENDER_RESULT` status pass,
  three captures, zero defect captures, `gl_compatibility` on Apple M4 Max
  through Metal OpenGL. Each 960x540 capture uses a valid generation 9 profile:
  100% at 960x540 logical, 125% at 768x432 under 1.25 scale, and 150% at 640x360
  under 1.5 scale. All three passed viewport clipping, visible sibling overlap,
  minimum-size, representative LineEdit text-fit and committed-font glyph
  checks. The race button label, visibility and bounds were checked explicitly.
- Render negative control: hiding the race button produced the expected
  `race_entry_hidden` defect at all three scales and exit 2; the runner accepts
  only those expected diagnostic lines and fails on any other engine error.
- Menu-save regression: exit 0, `MENU_PROFILE_SUMMARY` 34 checks, 0 failures;
  deliberate failure exited 1 as required.
- Licenses regression: exit 0, headless 266 checks, 0 failures; six render
  captures passed, six injected-heading-width captures were defects as required.
- Practice regression: exit 0, 47 checks, 0 failures across two complete cycles;
  deliberate failure and root-HUD mutation controls behaved as required.

## Artifacts

Ignored worker artifacts:

- `work/agents/54c43f16-e7a2-4b79-b875-75268f5689fc/race-entry/`
  contains `input-sha256.txt`, import/headless/render/negative logs and reports.
- `race-entry/render/main-menu-loaded-{100,125,150}.png` are the final captures.
  SHA-256 respectively:
  `bd3ffa96be5f59a3d543f9e5db54eec784489ddaea8029208bb6c27f7c1d57a8`,
  `6418ed804c5db5fdea7b5de44f950fbe9ed9cd791035acdfe6bfb102ef5d67ee`,
  `387db9a01e5cb50e59a7ac3e265874bf3a274024954ef842336f56c382f183b4`.
- `race-entry/render/race-entry-menu-render.json` contains exact per-scale
  geometry and source hashes.
- `race-entry/render-negative/race-entry-menu-render.json` records the injected
  hidden-entry defect.
- The menu-save, Licenses and Practice regression logs/captures are under the
  same worker directory.

The final three PNGs were opened and inspected: the new button is legible and
separate from adjacent entries at every scale, with all existing controls
visible. This is a visual inspection, not human acceptance approval.

## Limitations and remaining defect

- This is a kinematic graybox entry, not a finished race mode, Jolt handling,
  contact fidelity, save/reward integration or M4/M5 acceptance.
- Headless flow uses a synthetic button signal and the lab driver. No human
  driving, physical keyboard/controller, audio quality, exported application or
  physical high-DPI display was verified.
- Render scales are simulated UI scale transforms in a SubViewport, not an OS
  display-scaling check. Static geometry cannot prove every focus/hover state.
- The first focused run exposed a viewport-owned chase-rig teardown defect.
  RaceWorld now queues the rig's own free during `_exit_tree`, avoiding a
  synchronous removal while the scene tree is busy. The final lab asserts that
  `remaining_camera_paths` is empty after returning to the menu.
- No Git mutation, staging, commit, pull or push was performed by this worker.

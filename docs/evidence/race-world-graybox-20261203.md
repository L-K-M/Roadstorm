# Scene-driven RaceWorld graybox

Date: 2026-12-03
Source base: `689b33d`
Engine: `4.7.2.stable.official.ed1daf0bf`

## Scope

`scenes/race.tscn` and `RaceWorld` instantiate one Riviera `CourseSceneInstance`,
one eight-participant `RaceSimulation`, eight starter-car visuals, one chase
camera and one HUD. The human uses keyboard commands in the interactive scene;
the headless lab enables a deterministic Classic-steering/full-throttle driver.
The scene is explicitly kinematic: course collision proxies and car physics
bodies are absent, and no Jolt contact or handling acceptance is claimed.

The flow uses `GameFlow` for start, result submission, rematch and menu return.
The initial scenario is captured once and restored for every rematch, so a
finished race's mutable state cannot leak into the next attempt.

## Verification

The isolated source stage used the pinned engine and private caches. Final
coordinator results:

- Headless lab: 5/5 cases, 117 checks, 0 failures.
- Negative controls: 9/9 checks, 0 failures.
- Real Compatibility renderer: four 1280x720 captures, 0 failures, Apple M4 Max
  through Metal OpenGL. Draw calls ranged from 628 to 756 and sampled colors from
  495 to 536. The captures cover grid, running, results and rematch.
- A 5,000-tick diagnostic completed in about 4.4 seconds before the lab driver
  was changed to full throttle; the final automated human lap completed at tick
  7,875 in the separate probe.

The headless cases prove one course, one simulation, eight unique meshes, one
active camera, no physics objects, countdown/transform/HUD parity, pause/focus
isolation, finish/results, rematch identity and a real deferred transition to
the main menu. The render smoke proves the same ownership while drawing.

## Artifacts

Coordinator artifacts are under `work/agents/coordinator/`:

- `race-world-headless-final.log`
- `race-world-negative.log`
- `race-world-render/{01-grid,02-race-running,03-finish-results,04-rematch-grid}.png`
- `race-world-render/summary.json`
- `race-world-probe.log`

The images were inspected for gross layout/readability. This is not visual
approval, a performance benchmark, controller verification or release evidence.

## Limitations

- Kinematic route-local simulation, not Jolt car physics or contact fidelity.
- Graybox course/car presentation, not final Riviera art.
- One human chase camera, not four-player split-screen.
- Lab completion uses an automated human; no human-driven full-course run.
- No audio mix, physical controller, save/reward integration or M4/M5 acceptance.
- Main-menu entry and production packaging are not included in this slice.

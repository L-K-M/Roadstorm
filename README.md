# Roadstorm Racer!

> [!IMPORTANT]
> LLM disclosure: This codebase was written with substantial help from large language models: AI coding agents working from the [`AGENTS.md`](AGENTS.md) brief in this repo.

An original arcade racer in the style of early-90s flat-shaded polygon
games: untextured, brightly coloured roads and scenery, a chase camera low
behind the car, generous drifting and a clock that is always running out.

**Latest release:** none yet.

## Modes

- **Coast Run**: one long drive against the clock through traffic. Five
  levels of stages form a pyramid; every stage ends at a fork and the road
  you take decides the next stage, so there are five different goals.
  Checkpoints add time. Get fully past a moving car with a clean, close
  pass to earn one extra second. Fork signs on the HUD show both routes’
  distances and bend counts.
- **Circuit Race**: 1, 3 or 5 laps against seven rivals on Palm Bay,
  Red Rock, Alpine Ring or Neon City. At speed, line up behind a rival
  to build speed in their slipstream, then pull out to pass. Rivals
  benefit from the same effect.
- **Split Screen**: race two to four people on any circuit. Race each
  other or turn on CPU rivals to fill the eight-car grid.
- **Time Trial**: three laps alone, with best laps saved per course and car.

Four cars (wedge, hatchback, muscle car and roadster) with automatic or
manual gearboxes and four colour schemes each.

## Controls

| Action | Keyboard | Gamepad |
| --- | --- | --- |
| Accelerate | Up, W | Right trigger |
| Brake, reverse when stopped | Down, S | X, left trigger |
| Steer | Left/Right, A/D | Left stick, d-pad |
| Handbrake (drift) | Space | B |
| Boost while accelerating | F or Z | A |
| Shift up / down (manual) | E, Shift / Q, Ctrl | RB / LB |
| Change view | C | Y |
| Pause | Esc, P | Start |

To drift, turn in and tap the handbrake, or stab the brake briefly while
steering hard at speed. Keep the stick pointed into the turn to hold the
drift. Steer deeper to tighten your line, or ease the steering to open it.
When the rev counter shows **UNWIND**, centre the steering, release the
handbrake and stay on the throttle for a short exit boost. A quick tap
works even if you press steer and handbrake together.

## Local split screen

Choose **Split Screen**. The pad or keyboard that opens it takes the first
seat. To join, press **A** on another pad, **Enter** for the arrow keys or
**F** for WASD. Two people can share one keyboard.

Everyone can choose at once. Use left/right for a car and up/down for
paint. The control next to **Gearbox** switches between automatic and
manual. Once everyone has joined, press **Start** or **Space**. Choose
laps and optional CPU difficulty, then select a circuit to start.

| Action | Gamepad | Arrow keys | WASD |
| --- | --- | --- | --- |
| Join | A | Enter | F |
| Leave lineup | B | Backspace | Q |
| Change gearbox in lineup | Y | O | E |
| Drift | B | K | Space |
| Boost | A | L | F |
| Change view | Y | I | C |
| Shift down / up | LB / RB | U / O | Q / E |

Two players get equal top and bottom views, or side by side on ultrawide
screens. Three get a shared circuit map, race clock and standings in the
fourth corner. Four get a 2×2 grid. The race ends when every human has
finished. Split-screen times stay separate from solo records.

Pause with **Start** or **Esc** to see the controls. If a pad disconnects,
press **A** on a free pad to take its place, then resume. **Change Lineup**
lets you swap cars, players or courses. **Race Again** keeps the same setup.

## Stunts and boost

Take the yellow arrows at speed to launch, or stay on the other side to
keep steering through the landing zone. Look for orange boards on the
inside of a bend. Smash through them to cut the corner on dirt. The
panels stay down for the rest of the race. Dirt loosens the tyres and
shallow water slows the car. Rain, snow and blowing sand affect visibility.

Drift under power, get airborne, ride a rival’s slipstream, break boards
or make a clean close pass in Coast Run to fill the yellow gauge below
the rev counter. Hold boost on the throttle to spend as much as you like.
A full tank lasts four seconds. Release the button after emptying it to
arm the next burn. The short drift exit boost still works on its own.

Watch the skies on each lap. On Alpine Ring and Neon City, a helicopter
crosses on the first lap, an express train races the jump on the second
and the helicopter returns over dirt on the third. One-lap races include
both passes. A jet overtakes you along Palm Bay's beach and another
comes straight at you over Red Rock's dam. Five-lap races add two more
passes. In Coast Run, look out for jets on the final straight at
Sunset Bay and Harbor Lights.

The four rebuilt circuits and the new Coast Run routes have separate
record keys. Earlier times stay in the save file.

## Running from source

The project uses Godot `4.7.2.stable` (GL Compatibility renderer, typed
GDScript). Open the folder in the editor, or run:

```sh
godot --path .                       # title screen
godot --path . -- --coast            # straight into a Coast Run
godot --path . -- --race=red_rock    # straight into a circuit race
godot --path . -- --pixels           # try the arcade pixels option
```

The Options menu has music and effects volume, speed units, fullscreen,
anti-aliasing and arcade pixels (640x360 with hard pixel edges).

## Checks

```sh
tools/ci/run_checks.sh           # import, compile, all headless suites
tools/ci/run_checks.sh --quick   # one circuit and one Coast Run route
```

The suites live in `tests/` and run through the game's entry point
(`godot --headless --path . -- --test=<name>`):

- `compile_all` loads every script.
- `handling` measures acceleration, steering, turning circle and drifts.
- `afterburn` checks the 19 layouts, jump and bypass lines, breakable boards, dirt cuts and boost.
- `input_drive` drives the player car through the input actions.
- `local_input` checks independent simultaneous keyboard and gamepad inputs.
- `local_racing` joins players through the menus, checks the split layouts,
  races with two to four drivers and tests disconnection and rematch controls.
- `stage_joins` lays out every Coast Run stage and checks that each road
  continues its parent's surface at the fork without a step, and that the
  two roads out of a fork never cross or come back over their parent.
- `race_rules` checks that backing over the line never counts a lap, that
  overlapping cars always separate, and that an AI car passes only where
  there is room, without weaving.
- `menu_flow` clicks through the title, car, course and Coast Run pages and
  back again, and checks that every page fits the screen in arcade pixels.
- `coast_edges` runs the clock out on the tick of a fork or the goal and
  before a fork, and drives the player and traffic at the divider in the
  middle of a fork.
- `fork_ground` drives through forks and checks that nothing from the
  stage behind or the road not taken lies over the chosen road.
- `race_sim [track] [laps]` races eight AI cars and fails if one does not
  finish.
- `coast_sim [routes]` drives Coast Run routes (for example `LLLL,RRRR`) on
  autopilot and fails if a route misses its goal or a car leaves the road outside a planned jump.

CI runs the same script on the pinned official Godot editor after
verifying its digest, and builds the Linux and Windows packages.

## Layout

| Path | Contents |
| --- | --- |
| `src/core` | Settings, records, screen changes, input bindings |
| `src/vehicle` | Car physics (`car_body.gd`), car specs, mesh models |
| `src/track` | Road paths, circuits, Coast Run stages, themes, scenery |
| `src/render` | Flat-shading material, sky, mesh builder |
| `src/race` | Race and Coast Run controllers, AI, traffic, cameras, audio |
| `src/ui` | Menus, HUD, maps, results |
| `src/dev` | Course preview, prop gallery and performance log tools |
| `tests` | Headless suites |
| `tools/ci` | Check script and verified engine download |

## License

Original code is released under the [Unlicense](LICENSE); original art,
audio and the UI font are CC0. Godot and its components keep their own
licenses; see [`licenses/README.md`](licenses/README.md).

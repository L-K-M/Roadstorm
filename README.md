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
- **Cup Race** takes you through four races of three laps each with the
  same seven rivals. Pick Grand Tour, Wayfarer, Mirage or Beyond.
  The [cup guide](docs/cups.md) covers scoring, driving lines and all
  sixteen forecasts.
- **Circuit Race** lets you choose 1, 3 or 5 laps on any of the sixteen
  courses. Use left and right to change cups. At speed, line up behind a rival
  to build speed in their slipstream, then pull out to pass. Rivals
  benefit from the same effect.
- **Time Trial**: three laps alone, with best laps saved per course and car.

Ninety-three cars with automatic or manual gearboxes: wedge supercars,
rally cars and hot hatchbacks, grand tourers, roadsters, fastbacks,
muscle cars, Japanese sports cars, classics of the 1950s and 1960s,
single-seat racing cars and sports prototypes, and a handful of oddities.
A strip along the top of the car page shows a window of the roster with
an arrow at each end to page through it, and holding left or right runs
through the cars. Rivals drive seven different cars, chosen from those
closest to your car's top speed.

Every car is painted in the colours of the driver you pick. Up or down on
the car page opens the driver list, where each driver has a portrait, a
race number and a helmet in their colours; the helmet is the livery in
miniature. The seven rivals are the other drivers, each in a different
car. There are as many liveries as there are drivers. See the
[driver guide](docs/drivers.md).

**Pure Racing** is the default in Cup Race and Circuit Race. After choosing
a car, use **Rules** above the course list to switch to **Karting**.
Collect blue bolts for ten common powers and gold stars for sixteen
course specials. Your choice carries over between races. Each ruleset
has separate records. See the [item guide](docs/karting.md).

## Controls

| Action | Keyboard | Gamepad |
| --- | --- | --- |
| Accelerate | Up, W | Right trigger |
| Brake, reverse when stopped | Down, S | X, left trigger |
| Steer | Left/Right, A/D | Left stick, d-pad |
| Handbrake (drift) | Space | B |
| Boost while accelerating | F or Z | A |
| Shift up / down (manual) | E, Shift / Q, Ctrl | RB / LB |
| Use item in Karting | R or X | Right stick click, or LB with automatic gears |
| Change view | C | Y |
| Pause | Esc, P | Start |

To drift, turn in and tap the handbrake, or brake firmly while steering
hard at speed. The slide starts under braking, even with the throttle off.
Ease off the brake and keep steering into the turn to hold the drift.
Steer deeper to tighten your line, or ease the steering to open it.
When the rev counter shows **UNWIND**, centre the steering, release the
handbrake and stay on the throttle for a short exit boost. A quick tap
works even if you press steer and handbrake together.

## Stunts and boost

Take the yellow arrows at speed to launch, or stay on the other side to
keep steering through the landing zone. Look for orange boards on the
inside of a bend. Smash through them to cut the corner on dirt. The
panels stay down for the rest of the race. Dirt loosens the tyres and
shallow water slows the car.

Storms roll in during a drive. Watch for tail lights reflected in puddles,
powder on Alpine Ring and sand blowing across Red Rock. Wet or covered
tarmac widens your turns, especially near the edge of the road. Ease off
before a bend. Tunnels stay dry, and the road outside can stay slippery
after the sky clears. Snow and rain on the lens clear on their own.

Drift under power, get airborne, ride a rival’s slipstream, break boards
or make a clean close pass in Coast Run to fill the yellow gauge below
the rev counter. Hold boost on the throttle to spend as much as you like.
A full tank lasts four seconds. Release the button after emptying it to
arm the next burn. The short drift exit boost still works on its own.

Look out for a different encounter on each of the first three laps of
every circuit. Sakura Pass has carp windsocks, paper cranes and a maglev
crossing above the city. On Alpine Ring and Neon City, a helicopter
crosses on the first lap, an express train races the jump on the second
and the helicopter returns over dirt on the third. One-lap races include
both passes. A jet overtakes you along Palm Bay's beach and another
comes straight at you over Red Rock's dam. Five-lap races add two more
passes. In Coast Run, look out for jets on the final straight at
Sunset Bay and Harbor Lights.

The circuits and Coast Run routes have separate
record keys. Earlier times stay in the save file.

## Running from source

The project uses Godot `4.7.2.stable` (GL Compatibility renderer, typed
GDScript). Open the folder in the editor, or run:

```sh
godot --path .                       # title screen
godot --path . -- --coast            # straight into a Coast Run
godot --path . -- --cars --out=DIR   # contact sheets of every car, one PNG each
godot --path . -- --race=red_rock    # straight into a circuit race
godot --path . -- --race=apogee --karting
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
- `afterburn` checks all 31 layouts, jump and bypass lines, breakable boards, dirt cuts and boost.
- `cups` checks the routes, weather, landmarks, lap encounters and scoring.
- `karting` checks item actions, track specials, pickups, protection, portals and record keys.
- `weather` checks storm timing, grip, tunnel shelter, tyre tracks and the lens.
- `input_drive` drives the player car through the input actions.
- `stage_joins` lays out every Coast Run stage and checks that each road
  continues its parent's surface at the fork without a step, and that the
  two roads out of a fork never cross or come back over their parent.
- `race_rules` checks that backing over the line never counts a lap, that
  overlapping cars always separate, and that an AI car passes only where
  there is room, without weaving.
- `menu_flow` clicks through the title, car, cup, course and Coast Run pages and
  back again, and checks that every page fits the screen in arcade pixels.
- `coast_edges` runs the clock out on the tick of a fork or the goal and
  before a fork, and drives the player and traffic at the divider in the
  middle of a fork.
- `fork_ground` drives through forks and checks that nothing from the
  stage behind or the road not taken lies over the chosen road.
- `race_sim [track] [laps] [car] [--karting]` races eight AI cars and checks
  that everyone finishes and uses an item when enabled.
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
| `src/kart` | Karting pickups, powers, road effects and models |
| `src/race` | Race and Coast Run controllers, AI, traffic, cameras, audio |
| `src/ui` | Menus, HUD, maps, results |
| `src/dev` | Course preview, prop gallery and performance log tools |
| `tests` | Headless suites |
| `docs` | How the car models are built ([car-models.md](docs/car-models.md)) |
| `tools/ci` | Check script and verified engine download |

## License

Original code is released under the [Unlicense](LICENSE); original art,
audio and the UI font are CC0. Godot and its components keep their own
licenses; see [`licenses/README.md`](licenses/README.md).

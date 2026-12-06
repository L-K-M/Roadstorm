# Race start laboratory (wave-1 J01)

Regression lab for the RaceSimulation start, recovery, progress continuity,
wrong-way frame and Classic curvature-unit defects. It drives the real
`RaceSimulation`, `RaceState`, `RaceRules`, `ClassicPlanner` and `ArcadeMotor`
headless; it makes no rendering, Jolt, contact or gameplay-readiness claim.

```sh
tools/race_start_lab/run_validation.sh             # HEAD + owned overlay, must pass
tools/race_start_lab/run_validation.sh --baseline  # HEAD simulation/planner, lab only
```

The runner exports a plain `git archive` of the checkout's committed `HEAD`,
overlays `src/race/race_simulation.gd`, `src/race/classic_planner.gd` and
`tools/race_start_lab/**` (only the lab with `--baseline`), imports privately
and runs the validator under the shared engine lock and `timeout -k 5`. On a
pass it runs `failure_probe.gd`, which must exit 3 with every check failing.
Options: `--timeout SECONDS` (default 900 per engine stage), `--log FILE`,
`--keep-scratch`, `--project`, `--godot`, `--lock`, `--stage-root`.

## Inputs

- The six catalog courses, built as RaceWorld builds them: committed source
  sampled at 8 m, closed transported frame table, gates every 80 m with a
  midpoint gate before an interval over 100 m.
- The committed 1 km open Riviera slice (4 m samples, 100 m gates) used by the
  seeded race and learning bridge labs.
- RaceWorld's eight-car field: slot 0 sparrow, then sparrow/comet/slidewinder
  by `slot % 3`, so equal recipes never share a grid row. Slot 0 is AI here.
  RaceWorld's options: one lap, rookie, seed 20261203, 3 s countdown.
- Synthetic open arcs of 100 m and 1 km radius for curvature units.

All position checks use `route_position()`, derived from the physical station
and RaceState's lap and next gate, not from `RaceSimulation.distance_m`.

## Cases and checks

Per course (six catalog courses and the open slice):

- `start_*`, for the Classic AI with no overrides (`classic`) and a scripted
  full-throttle, zero-steer lab driver (`lab`): grid slots are distinct and
  behind the start line; the countdown leaves them in place; the first tick
  after GO moves no car more than 2 m and keeps cars distinct; zero recoveries
  in 600 running ticks; route position continuous every tick (recoveries
  excepted); the race runs to its end and all eight cars finish. Cars that
  share a finish tick are recorded under `shared_finish_ticks`, not failed:
  RaceState ranks them (laps, next gate, progress, participant ID) and
  `tools/race_state_lab` checks those tie groups, while which cars tie
  differs between hosts.
- `idle_recovery_*`: all eight cars idle from GO. Every car must be recovered
  (stuck) within 600 ticks while its next gate is gate 1 (segment 0); every
  recovery ends at or behind the car's route position and keeps the route gap
  to its nearest neighbour ahead and behind within 1 m; cars never coincide.
- `segment0_stop_*`: the pole car drives to 25 m past the line, brakes to
  0.4 m/s and idles; it must be recovered past the line and short of gate 1,
  at or behind its position, with neighbour gaps kept within 1 m.

Per catalog course, `wrong_way_*`: the most aligned sample (alignment at least
0.95, 60 m clear of the line) for each road-plane cardinal direction (world
-Z, +X, +Z, -X). A car placed there facing against the route at 8 m/s with
full throttle must raise `wrong_way`, accept no gate and cause no recovery; the
same car facing the route must never raise it. The placement writes RaceState
private progress/gate fields because RaceState has no mid-race placement API.

`curvature_units`: on the 100 m arc, `RaceSimulation._observation()` reports
about 0.01 1/m and `ClassicObservation.from_record()` decodes the same from a
feature-17 value encoded as the bridge encodes it (`_curvature_at()`, signed
curvature x 100 m, about 1.0). On the 1 km arc both paths give about 0.001
1/m and the Classic plan's proposed pace stays above the `CORNER_PACE_MIN`
floor.

## Scope limits

Shortcut-penalty resets (missed gate, progress jump, off-corridor) return to
the rules' reset anchor and are allowed to move a car back by more than 1 m;
the 1 m gap bound applies to the stuck recoveries this lab provokes. The
kinematic route-locked harness has no contacts, so cars may pass through each
other after the first tick; coincidence is checked on the grid, at GO and for
the idle field only.

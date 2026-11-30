# M3.4 eight-car physics stress laboratory

Headless physics stress laboratory for the M3.4 simulation budget. It
instantiates eight real `scenes/laboratory/drive_lab.tscn` cars on committed
handling-lab road, drives them with provisional deterministic commands, and
measures the per-tick CPU wall time of the eight real `DriveLab.step_once()`
calls through the committed `MotorBodyAdapter`.

## Scope

This slice measures the simulation budget and the contact seam:

- eight real `DriveLab` scenes are instantiated, configured with the same
  DriveLab laboratory motor tuning and adapter config, and stepped exactly
  once per 60 Hz physics frame;
- one shared committed `HandlingLab` world replaces the eight scene-local
  copies, so the static broadphase is not multiplied by the grid and the cars
  genuinely interact on one road;
- a closing 2x4 grid on the committed 500 m straight produces real car-car
  contacts through the committed swept prediction/commit path;
- a straight free-running control and a sweeper bend free-running control
  prove the grid can run without contact, including eight cars cornering
  through the committed 90-degree bend;
- per-tick wall time, contact/wall-contact counts, nonfinite and stuck
  refusals, and a same-host repeat run are reported.

It does **not** render, create viewports, mix audio, run scenery triggers, run
per-tick safety, verify a physical controller, or claim M3.4 or M3.5
acceptance. Four-view rendering, mix budgets and physical controller
verification remain separate evidence.

## Representative route section

The committed handling lab is the only real drivable road in the repository at
this revision. The measured sections are:

- `straight` bay: the authored 500 m asphalt straight, 12 m wide, used for the
  contact scenario and the free-running control;
- `sweeper` bay: the authored 50 m approach straight plus the committed
  90-degree left arc (120 m radius, 12 m wide) and 50 m exit, used for the
  bend control.

The grid is a 2x4 pack at lateral +/-2.0 m. The road is 12 m wide, so the two
1.8 m hulls leave 2.2 m between them and 3.1 m to each edge. The contact grid
uses 6 m longitudinal row gaps; the fast rear rows close into the slow front
rows. The controls use 20 m gaps (straight) and 5 m gaps (sweeper approach).

The provisional commands are ordinary normalized `DriverCommand`s. The bend
control switches from zero steer to the constant-curvature steer
`-1 / (120 * 0.05)` at the authored 50 m approach end; the committed motor's
yaw rate is `steer * yaw_gain_grip * speed`, so that steer follows the 120 m
radius independently of speed.

## Files

| Path | Role |
| --- | --- |
| `validate_eight_car_stress_lab.gd` | headless `SceneTree` entry point |
| `eight_car_stress_lab_driver.gd` | cases, assertions, JSON result lines |
| `eight_car_stress_lab.gd` | eight-car laboratory, timing and telemetry |
| `eight_car_stress_lab_checks.gd` | assertion collectors and authored scenarios |
| `failure_probe.gd` | deliberate failing-check proof (exit 3) |
| `run_eight_car_stress_lab.sh` | plain-archive staging, pinned engine, lock, timeouts |

## Running

```sh
tools/eight_car_stress_lab/run_eight_car_stress_lab.sh --help
tools/eight_car_stress_lab/run_eight_car_stress_lab.sh
tools/eight_car_stress_lab/run_eight_car_stress_lab.sh --log /path/to/validator.log
```

Use `--project`, `--godot`, `--lock`, `--stage-dir` and `--timeout` to point at
a source tree, the engine binary, the shared test lock, the ignored staging
base and the engine call bound. Defaults resolve against the live checkout,
`work/tmp` for staging and the coordinator
`work/agents/coordinator/godot-test.lock`.

The runner freezes tracked source with `git archive HEAD`, overlays only this
owned directory, gives the engine private `HOME`/`TMPDIR`/XDG directories,
verifies the pinned engine version, runs a headless import, then runs the
validator and the deliberate failure probe. Every engine call is serialized on
the shared lock with `/usr/bin/lockf -k` and wrapped in `timeout -k 5`. Exit 0
means the validator reported `"pass":true` with zero failed checks and the
failure probe exited nonzero with `"pass":false`.

## Result surface

One `EIGHT_CAR_STRESS_RESULT <json>` line per case and one
`EIGHT_CAR_STRESS_SUMMARY <json>` line, plus `CHECKS_TOTAL`/`CHECKS_FAILED`.
Cases are `straight_grid_contact`, `straight_free_control`,
`sweeper_bend_control` and `repeat_straight_grid_contact`.

Each scenario reports:

- `ticks`, `warmup_ticks`, and one `step_samples_us` sample per measured tick;
- `p50_us`, `p95_us`, `p99_us`, `max_us`, `mean_us` and `per_car_mean_us`
  (nearest-rank percentiles over the measured samples);
- `step_time_total_us` (sum of the eight-car step blocks) and
  `run_wall_time_us` (wall clock around the measured run);
- `contact_car_ticks`, `wall_contact_car_ticks`, `ticks_with_contact`,
  `ticks_with_wall_contact`;
- `refusal_ticks`, `refusal_reasons`, `nonfinite_state_ticks`, `halted_cars`,
  `failed_cars`, `stuck_cars`;
- per-car `steps_called`, `ticks_committed`, `contact_ticks`,
  `wall_contact_ticks`, `max_substeps`, final station/speed/heading/grounded
  state and collision layer/mask;
- `final_digest`, an exact final-state digest compared by the repeat case.

The summary reports the committed BENCHMARKS target
`target_p99_us = 4000`, the worst measured `worst_p99_us`, whether the slice
meets it, and the dominant cost. It sets `synthetic_witnesses: false`,
`rendering_evidenced: false`, `audio_mix_evidenced: false`,
`controller_verification: false`, `m3_4_acceptance: false` and
`m3_5_acceptance: false`.

## Timing method and limits

A sample is the wall time of one measured tick: the eight `DriveLab.step_once`
calls, from the first car's entry to the last car's return. The engine's own
physics step and main-loop overhead are outside the sample and are visible in
`run_wall_time_us`. The first 30 ticks after placement are stepped as warmup
and discarded. Percentiles are nearest-rank over the measured samples.

The laboratory is a shared host. Tail samples can be stretched by host
preemption, so the p99 and max are properties of the run as well as the lab;
the runner prints the host load average. The p50 and the per-car mean are the
stable indicators. The dominant cost is the eight real adapter
swept-prediction/commit calls against the shared handling-lab colliders; the
static world is one copy, and the per-car mean scales with the grid.

The committed target is an initial product budget for the full game tick. This
slice has no rendering, scenery triggers, per-tick safety or controller work,
so a pass here is necessary but not sufficient for M3.4.

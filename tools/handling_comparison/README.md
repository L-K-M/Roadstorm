# M1.7 handling-comparison laboratory

A headless laboratory that runs the three stock starter cars through the
authored sweeper and hairpin fixtures on the real `DriveLab`
`ArcadeMotor`/`AutomaticGearbox`/`MotorBodyAdapter` commit path, and reports
per-car elapsed time, grounded ticks, contact/wall ticks, maximum absolute
lateral error and the stock spread.

This is a **first grip-line measurement, not M1.7 acceptance**. It does not
claim the 5% sweeper target, a drift/grip parity result, a lap, or a
mixed-course benchmark. The scripted drift controller named by the fixtures is
not implemented in this repository, and the real motor slice has no drift yaw
or lateral-damping fields to receive one, so the drift leg is reported as an
explicit gap rather than fabricated.

## What runs

- `scenes/laboratory/drive_lab.tscn` is instantiated unchanged. Its own
  `ArcadeMotor`, `AutomaticGearbox`, `CharacterBody3D` hull and
  `MotorBodyAdapter` commit path are the only motion path.
- Each `content/cars/starter/{comet,sparrow,slidewinder}.json` handling block
  is mapped to a typed `HandlingDefinition` by the committed
  `HandlingRecipeMapper`, then to `ArcadeMotor.MotorTuning` with the authored
  acceleration curve, braking, aerodynamic/rolling drag, `yaw_gain_grip`,
  `lateral_damping_grip_per_s`, `max_yaw_rate_rad_s` and all four reverse
  bounds. The lab asserts exact field equality; it does not tune, scale or
  substitute a coefficient.
- The ordinary `CalibrationDriver` (the only controller the existing
  calibration bridges supply) follows the authored fixture geometry from
  `tools/calibration_path_lab` and `tools/calibration_hairpin_path_lab`.
- Each run starts at the authored spawn marker with the fixture's authored
  rolling entry speed (sweeper 30 m/s, hairpin 18 m/s) and heading 0, and is
  measured from station 0 to the authored finish station.
- Ten runs per car per fixture are recorded. The runs are same-host
  deterministic; the lab compares them and reports the worst repeat difference.

### Speed profile

The existing path sources carry provisional constant target speeds (12 m/s
sweeper, 18 m/s hairpin). The authored fixtures specify a 30 m/s sweeper entry
and an 18 m/s hairpin entry. The default profile substitutes the fixture entry
speed as the controller's constant target so the car is not deliberately
braked below its authored entry. This is a controller profile input, not a car
coefficient. `--provisional-profile` restores the existing path sources'
target speeds. In this revision the cars are drag-limited below both targets,
so the two profiles produce the same steady-state speed.

## Command

From the repository root:

```sh
timeout 900 sh tools/handling_comparison/run_validation.sh \
  --timeout 600 --outer-timeout 900 \
  --log <job-dir>/handling_comparison.log \
  --summary-out <job-dir>/handling_comparison_summary.json
```

Options: `--project DIR`, `--godot BIN`, `--lock FILE`, `--timeout SECONDS`,
`--outer-timeout SECONDS`, `--log FILE`, `--summary-out FILE`, `--sha SHA`,
`--runs N`, `--provisional-profile`, `--keep-scratch`.

The runner defaults `GODOT_BIN` to the coordinator's private M0.1 install. From
a plain source archive outside the live repository, pass `--godot <path>` (or
set `GODOT_BIN`) to the pinned editor; without it the runner exits 2 with a
clear message.

The runner freezes a plain `git archive` of the resolved SHA (or copies a
project directory without Git metadata), overlays only
`tools/handling_comparison/`, stages private `HOME`/`TMPDIR`/XDG directories,
imports, and runs the validator plus the deliberate failure probe. Every engine
call is serialized on `work/agents/coordinator/godot-test.lock` with
`/usr/bin/lockf -k` and bounded by an outer timeout. It never writes the live
checkout's `.godot/` cache.

Exit codes: `0` validator passed and the failure probe exited nonzero with
`"pass":false`; `1` a validator check, output gate or probe expectation failed;
`2` unsafe arguments or an unusable/mismatched engine.

## Output

The validator prints one `HANDLING_COMPARISON_CASE {...}` line per case, then
`HANDLING_COMPARISON_SUMMARY {...}` and `CHECKS_TOTAL=n CHECKS_FAILED=n`, and
exits 0/1. The summary JSON contains, per fixture and per car:

- `elapsed_ticks`, `elapsed_time_s`, `crossing_station_m`;
- `grounded_ticks`, `ticks`, `contact_ticks`, `wall_contact_ticks`;
- `max_abs_lateral_error_m`, `max_nearest_distance_m`, `min_station_delta_m`;
- `min_speed_m_s`, `max_speed_m_s`, `final_speed_m_s`;
- `start_ground`/`final_ground` collider identity, `gear_indices_seen`;
- `clean`, `stop_reason`, and the per-run repeat comparison;
- `median_elapsed_time_s` and `stock_spread`.

The deliberate probe prints `HANDLING_COMPARISON_FAILURE_PROBE {...}` with
`"pass":false` and exits 3.

## Cases

| Case | Coverage |
| --- | --- |
| `authored_car_mapping` | three starter recipes parse, map through `HandlingRecipeMapper`, and produce a valid `MotorTuning` whose fields equal the authored values exactly |
| `sweeper_grip_comparison` | ten clean real runs per car over the authored sweeper, repeat comparison, stock spread |
| `hairpin_grip_comparison` | ten clean real runs per car over the authored hairpin, repeat comparison, stock spread |
| `stock_spread_report` | per-fixture spread and the equal-weight mean-of-medians mixed spread, with the documented 5% flag |
| `drift_controller_gap` | records that `ArcadeMotor.MotorTuning` has no drift yaw/damping fields and that no scripted drift controller exists |
| `mapping_refusal_control` | a corrupted 1.0.0 recipe is refused by the committed mapper with diagnostics |

## Limits

- One pinned local engine and backend; no cross-host or cross-version claim.
- The drift leg is unavailable: no `scripted_drift` controller exists, and the
  real motor slice has no drift yaw/damping fields. `paired_runs_completed` is
  0 with the reason recorded; the ten grip runs per car are repeat evidence,
  not grip/drift pairs.
- `grounded_ticks` is the committed `CarState.grounded` flag, which the M1.1
  motor slice carries unchanged; the lab also probes the authored terrain
  collider at the start and after the finish, but it does not re-evaluate
  ground contact every tick.
- The authored provisional drag coefficients, interpreted by the real
  motor's quadratic drag model, limit these cars to roughly 4-5 m/s. The
  elapsed times are therefore drag-dominated; this is a property of the
  authored coefficients and the real motor, not a lab slowdown.
- The measured section is station 0 to the authored finish station. It is not
  a lap, a race, or a mixed-course benchmark.
- The stock spread here is a two-fixture equal-weight mean of medians, not the
  full BENCHMARKS mixed-course benchmark.
- No `src/` file is modified by this lab.

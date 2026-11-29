# M1.7 handling-comparison laboratory

A headless laboratory that runs the three stock starter cars through the
authored sweeper and hairpin fixtures on the real `DriveLab`
`ArcadeMotor`/`AutomaticGearbox`/`MotorBodyAdapter` commit path, and reports
per-car elapsed time, grounded ticks, contact/wall ticks, maximum absolute
lateral error and the stock spread.

This is a **first grip-line measurement, not M1.7 acceptance**. It does not
claim the 5% sweeper target, a drift/grip parity result, a lap, or a
mixed-course benchmark. The scripted drift controller named by the fixtures is
not implemented in this repository, and DriveLab does not integrate
`DriftPhaseModel` even though `ArcadeMotor.MotorTuning` now carries drift yaw
and lateral-damping fields, so the drift leg is reported as an explicit gap
rather than fabricated.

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
target speeds. Before the M1.7 drag reconciliation the cars were drag-limited
below both targets and the two profiles produced the same steady-state speed;
after the reconciliation (see Measured results) the cars sustain the default
fixture-entry target and the profiles differ.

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
| `drift_controller_gap` | records that `ArcadeMotor.MotorTuning` has drift yaw/damping fields but no scripted drift controller is wired into DriveLab |
| `mapping_refusal_control` | a corrupted 1.0.0 recipe is refused by the committed mapper with diagnostics |

## Measured results

Two recorded runs of this laboratory exist. Both used the pinned
`4.7.2.stable.official.ed1daf0bf` editor and the real Jolt backend, ten clean
runs per car per fixture, the `fixture_entry_speed_as_constant_target`
profile, and the station-0-to-finish-station section.

### First run (commit `be825d6`, recorded in `3aa24da`)

With the authored provisional `handling.drag.aerodynamic` values
(0.30/0.35/0.40), interpreted by the real motor's quadratic drag model, the
cars settled at 4.68/4.48/3.98 m/s (Sparrow/Comet/Slidewinder) instead of
their declared 212/222/230 km/h. Result: 111 checks passed, stock spread
**17.99% sweeper** and **18.19% hairpin** against the 5% aim.

### Second run (after the M1.7 drag reconciliation)

`handling.drag.aerodynamic` was derived per car from its declared top speed
and authored acceleration curve under the real motor model
(`(a_top - drag_rolling) / v_top^2`); see
[`docs/evidence/m17-drag-reconciliation-20261128.md`](../../docs/evidence/m17-drag-reconciliation-20261128.md).
The recipes now validate in both checker modes, bake through the committed
baker, and settle at 211.91/221.87/229.85 km/h on the real motor.

Validator exit 0, `CHECKS_TOTAL=111 CHECKS_FAILED=0`, 6/6 cases passed, and
the deliberate failure probe exited 3 with `"pass":false`. Per case:
`authored_car_mapping` 41 checks, `sweeper_grip_comparison` 20,
`hairpin_grip_comparison` 20, `stock_spread_report` 9,
`drift_controller_gap` 3, `mapping_refusal_control` 3. Every run reached
`finish_reached` with zero contact ticks and zero wall-contact ticks, and the
worst repeat difference was 0.0 s for every car on both fixtures.

| Fixture | Car | Median elapsed (s) | Ticks | Min speed (m/s) | Max speed (m/s) | Max abs lateral error (m) |
| --- | --- | --- | --- | --- | --- | --- |
| Sweeper (30 m/s entry, 288.496 m) | Sparrow | 9.6167 | 577 | 29.746 | 29.993 | 1.7613 |
| Sweeper | Comet | 9.6333 | 578 | 29.728 | 29.992 | 1.7554 |
| Sweeper | Slidewinder | 9.6333 | 578 | 29.695 | 29.991 | 1.7428 |
| Hairpin (18 m/s entry, 154.248 m) | Sparrow | 8.2500 | 495 | 17.748 | 17.997 | 2.9202 |
| Hairpin | Comet | 8.2500 | 495 | 17.747 | 17.997 | 2.9118 |
| Hairpin | Slidewinder | 8.2500 | 495 | 17.747 | 17.996 | 2.8886 |

| Stock spread | First run | Second run |
| --- | --- | --- |
| Sweeper | 17.99% | 0.1733% |
| Hairpin | 18.19% | 0.0000% |
| Combined equal-weight mean of medians | not recorded as within target | 0.0933% |

All three second-run spreads are within the documented 5% aim. Read this with
the controller-limited caveat in Limits: the `CalibrationDriver` holds a
constant target speed that all three cars now sustain, so the residual spread
measures controller and geometry differences rather than the cars'
performance envelopes.

## Limits

- One pinned local engine and backend; no cross-host or cross-version claim.
- The drift leg is unavailable: no `scripted_drift` controller exists, and the
  motor kernel has drift fields but DriveLab does not integrate them.
  `paired_runs_completed` is 0 with the reason recorded; the ten grip runs per
  car are repeat evidence, not grip/drift pairs.
- `grounded_ticks` is the committed `CarState.grounded` flag, which the M1.1
  motor slice carries unchanged; the lab also probes the authored terrain
  collider at the start and after the finish, but it does not re-evaluate
  ground contact every tick.
- The first run's authored provisional drag coefficients were inconsistent
  with the real motor's quadratic drag model and limited the cars to roughly
  4-5 m/s. The M1.7 drag reconciliation derived per-car coefficients from the
  declared top speed and acceleration curve
  ([evidence record](../../docs/evidence/m17-drag-reconciliation-20261128.md));
  the current recipes settle at 211.91/221.87/229.85 km/h on the real motor.
  The remaining times are controller-limited, not drag-limited.
- The measured section is station 0 to the authored finish station. It is not
  a lap, a race, or a mixed-course benchmark.
- The stock spread here is a two-fixture equal-weight mean of medians, not the
  full BENCHMARKS mixed-course benchmark.
- No `src/` file is modified by this lab.

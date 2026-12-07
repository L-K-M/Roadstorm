# M1.7 handling-comparison laboratory

> **Retired on 0d73387, not registered in `tools/ci/labs.list`.** This lab
> maps 13 motor fields without the J07 friction group, so since `e9729b2` it
> measures a tuning no product path uses; its drift and slip schedules hold
> a speed setpoint of drift damping times corner radius, a premise the J07
> model removed (`docs/evidence/m1-handling-model-decision-20261203.md`,
> problem 3), and its surge legs expect DriveLab's pre-J26 clean-exit
> trigger (`1c6a1b7`). On 0d73387 107 of 557 checks failed. The J39
> laboratory (`tools/grip_drift_comparison/`, registry row
> `grip_drift_full`) measures grip, drift, slip band and surge on the same
> fixtures with the product tuning and controllers built for the J07 model.
> Its no-handbrake drift controls, full-blend and repeat checks run on the
> product tuning in `calibration_hairpin_sustained`
> (`tools/calibration_hairpin_physical_lab/`). The side-by-side check list
> is in
> `docs/evidence/quarantine-handling-20261206.md`. The text below describes
> the lab as it was before retirement.

A headless laboratory that runs the three stock starter cars through the
authored sweeper and hairpin fixtures on the real `DriveLab`
`ArcadeMotor`/`AutomaticGearbox`/`MotorBodyAdapter` commit path, and reports
per-car elapsed time, grounded ticks, contact/wall ticks, maximum absolute
lateral error and the stock spread for a grip schedule, a scripted drift
schedule and a slip-holding schedule.

This is a **first grip, drift, slip and surge measurement, not M1.7
acceptance**. It
does not claim the 5% sweeper target as a ratification, a drift/grip parity
result, a lap, or a mixed-course benchmark. The drift schedule drives the
committed `DriftPhaseModel` through entry, sustained drift, recovery and grip
restore. The authored `yaw_gain.drift` and `lateral_damping.drift_per_s`
coefficients are mapped through `HandlingRecipeMapper`/`HandlingDefinition` into
`ArcadeMotor.MotorTuning`, so the recorded blend changes the motor response;
each drift cell also repeats the identical scripted schedule with a
grip-copied-tuning control to isolate that response from the steering
schedule. The lab tunes no car coefficient. The surge leg runs the same
scripted drift schedule with the DriveLab surge episode set to deltas
0.0/0.5/1.0/1.5 m/s and records the BENCHMARKS exit-speed and next-100 m
metrics.

M1.3 tuning pass (2026-11-30). The authored `lateral_damping.drift_per_s`
values (2.6/2.5/3.2 per s) could not hold the useful-slip band once the motor
gained its lateral-grip path. The committed motor rotates the travel direction
at exactly the drift lateral damping rate once the slip exceeds the one-tick
correction cap, so a sustained drift around a corner of radius `R` at speed `v`
requires `drift_per_s = v / R`. All three starters now use the derived value
`0.28` rad/s, which corresponds to 33.6 m/s on the authored 120 m sweeper and
8.4 m/s on the authored 30 m hairpin. The drift and slip schedules accept a
caller-supplied sustained-drift speed setpoint so each scripted leg holds that
operating point instead of the fixture entry speed. With those setpoints the
slip schedule holds the band for every starter on both fixtures; this is a
bounded comparison measurement, not M1.3/M1 acceptance.

## What runs

- `scenes/laboratory/drive_lab.tscn` is instantiated unchanged. Its own
  `ArcadeMotor`, `AutomaticGearbox`, `CharacterBody3D` hull and
  `MotorBodyAdapter` commit path are the only motion path.
- Each `content/cars/starter/{comet,sparrow,slidewinder}.json` handling block
  is mapped to a typed `HandlingDefinition` by the committed
  `HandlingRecipeMapper`, then to `ArcadeMotor.MotorTuning` with the authored
  acceleration curve, braking, aerodynamic/rolling drag, `yaw_gain_grip`,
  `yaw_gain_drift`, `lateral_damping_grip_per_s`,
  `lateral_damping_drift_per_s`, `max_yaw_rate_rad_s` and all four reverse
  bounds. The lab asserts exact field equality against both the typed handling
  and the source recipe; it does not tune, scale or substitute a coefficient.
- The grip schedule uses the ordinary `CalibrationDriver` (the only controller
  the existing calibration bridges supply) over the authored fixture geometry
  from `tools/calibration_path_lab` and `tools/calibration_hairpin_path_lab`.
- The drift schedule is `HandlingDriftSchedule`: the same fixture paths and a
  deterministic handbrake rising edge plus a bounded bang-bang steering
  overlay while the drift window is active. When the plan supplies a speed
  setpoint the schedule overrides the follower's throttle/brake with it; the
  comparison passes `drift_per_s * corner_radius` so the sustained cornering
  rate matches the authored corner. The schedule reads no car coefficient
  object; every car receives the same window, steer level and hysteresis.
- The slip schedule is `HandlingSlipSchedule` (version 2.0.0): it taps the
  handbrake one entry-blend time before the authored corner entry, alternates
  the bounded lock through ENTRY so the velocity stays with the nose on the
  straight approach, then holds a signed 20 degree slip target inside the
  authored corner with a hysteresis countersteer controller. It stops holding
  eight metres before the corner exit so recovery realigns the car before the
  exit straight. It reads no car coefficient object; the caller supplies the
  same `drift_per_s * corner_radius` speed setpoint, and every car receives
  the same window, target and gains. The leg also runs a disabled-controller
  control with the ordinary calibration follower.
- DriveLab owns one `DriftPhaseModel.State` and laboratory tuning, proposes
  once per committed tick and forwards the returned `drift_blend` and
  `stability_factor` to the motor. The lab records phase, blend, slip,
  stability factor and transition events from the laboratory-owned drift log.
- A disabled-schedule control uses the ordinary calibration follower with the
  same start and path. It must stay in `GRIP` with zero peak blend and no
  SUSTAINED tick.
- A grip-copied-tuning control repeats the same scripted drift schedule with a
  `MotorTuning` whose drift slots equal the grip slots, reproducing the old
  `MotorTuning.make()` default. Its committed final heading/velocity must
  differ from the authored-tuning drift run by more than the deterministic
  repeat tolerance, proving the authored drift coefficients reach the motor
  rather than only changing the steering schedule.
- The drift/grip elapsed-time ratio is recorded per car with its 60 Hz
  tick-noise bound. The drift leg disables the surge so the ratio isolates the
  drift response; the surge leg measures that mechanic separately.
- The surge leg repeats the same scripted drift schedule with
  `lab.surge_tuning.delta_m_s` set to 0.0 (off), the laboratory default 1.0
  (on) and the other authored candidates 0.5/1.5. Each run records the clean
  drift-exit tick from the laboratory drift/surge telemetry, the committed
  speed at exactly 0.5/1/2 s after that exit, and the elapsed time over the
  next 100 m of travel since the exit position (sub-tick interpolated inside
  the crossing tick). Ten clean paired runs per car per fixture are required
  for the off/on legs and for each candidate.
- Each run starts at the authored spawn marker with the fixture's authored
  rolling entry speed (sweeper 30 m/s, hairpin 18 m/s) and heading 0, and is
  measured from station 0 to the authored finish station. The drift and slip
  schedules then override throttle/brake toward their derived sustained-drift
  speed setpoint; the grip leg keeps the follower's entry-speed target.
- Ten runs per car per fixture are recorded for each of the grip and drift
  schedules, plus one disabled-schedule control run per car per fixture. The
  runs are same-host deterministic; the lab compares them and reports the
  worst repeat difference.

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

The grip leg keeps the follower's fixture-entry speed. The drift and slip legs
override throttle/brake with the sustained-drift speed setpoint
`drift_per_s * corner_radius` (33.6 m/s sweeper, 8.4 m/s hairpin for the
tuned `0.28` rad/s coefficient), floored at 13 m/s before the corner entry so
the drift model's 12 m/s entry condition is met. This is a controller input,
not a car coefficient.

### Drift schedule

For each fixture the drift window opens five metres before the authored
corner entry and closes ten metres after the authored corner exit:

| Fixture | Window opens (station) | Window closes (station) |
| --- | --- | --- |
| Sweeper | 45.0 m (corner entry 50.0 m) | 248.4956 m (corner exit 238.4956 m) |
| Hairpin | 25.0 m (corner entry 30.0 m) | 134.2478 m (corner exit 124.2478 m) |

On the first tick inside the window the schedule raises the handbrake for
exactly one tick. That rising edge, the car's forward speed above the model's
12 m/s design floor, and the schedule's 0.6 steer magnitude satisfy the
`DriftPhaseModel` entry conditions. During the window the steer sign follows
the calibration driver's lookahead bearing: a bearing larger than 0.01 rad
in either direction flips the sign, otherwise the previous sign is held. The
resulting full-magnitude alternating lock keeps `|steer|` above the model's
0.2 unwind threshold while the nose tracks the authored corner instead of
applying one continuous lock. Outside the window the ordinary calibration
command returns, its steer falls below the unwind threshold, and the model
records the steering-unwind recovery and grip-restored transition.

With the tuned `0.28` rad/s drift damping the sustained travel-direction rate
is far below the authored corner rates, so the drift schedule receives the
speed setpoint `drift_per_s * corner_radius` from the comparison and holds it
through the window. The bang-bang bearing law then only selects the nose
direction and the slip sign; the travel direction follows the authored corner
at `drift_per_s` rad/s. The grip-copied-tuning control omits the setpoint and
keeps the ordinary follower speed.

### Slip-holding schedule

The slip schedule raises the handbrake when the remaining distance to the
authored corner entry equals one `DriftPhaseModel` entry-blend time at the
current speed (`speed * 0.2 s`, plus a half-metre margin). During ENTRY it
alternates the bounded lock every tick; with the high grip blend the velocity
stays with the nose and the straight approach remains on line. At the corner
entry it switches to a hysteresis controller on the signed slip error: the
steer sign flips when the slip leaves a 0.5 degree band around the 20 degree
target. Because the yaw demand saturates the motor's yaw-rate cap throughout
the window, this bang-bang countersteer PWM-drives the average yaw rate to the
drift damping value and holds the slip near the target; the travel direction
follows the authored corner at `drift_per_s` rad/s because that is exactly the
rate at which the tires rotate the velocity. Holding stops eight metres before
the corner exit, the ordinary follower command returns, its steer falls below
the unwind threshold, and the phase model recovers and restores grip before
the exit straight.

The signed target is 20 degrees with the sign of the authored turn (a left
corner targets positive `slip_deg()`, because positive slip means the
velocity points right of the nose). The caller supplies the sustained-drift
speed setpoint `drift_per_s * corner_radius`; the schedule itself carries no
car coefficient object and applies the same window, target and gains to every
starter.

The leg measures, per car per fixture over the `SUSTAINED` ticks, the signed
and absolute slip minimum/median/maximum, the useful-slip tick count (the
`DriftPhaseModel` 12-40 degree band), the entry and exit ticks, the elapsed
time, grounded ticks and contact/wall ticks, and reports whether the band is
held. A disabled-controller control uses the ordinary calibration follower
with the same start and path and must not hold the band.

Measured on the pinned engine with the tuned `0.28` rad/s coefficient and the
speed setpoints, all three starters hold the band on both fixtures (see the
sixth run under Measured results). The earlier fifth-run result below is the
pre-tuning measurement and is retained as history.

### Surge measurement

The surge case uses the drift schedule and varies only
`DriveLab.SurgeTuning.delta_m_s` (duration 0.5 s and retrigger cooldown 2.0 s
stay at the laboratory defaults). A clean steering-unwind exit starts one
surge episode; the lab records the trigger count and the pure curve's
cumulative grant, and the case asserts the grant reaches the configured delta
by two seconds. With the tuned drift damping the drift schedule targets the
sustained-drift speed `drift_per_s * corner_radius`, so the surge exit speeds
in the sixth run are 33.5 m/s (sweeper) and 8.35 m/s (hairpin) rather than the
fixture entry speeds used by the earlier runs.

Both compact authored fixtures end before 100 m past the drift exit (the
sweeper drift exits near station 253 m with the path ending at 288.4956 m;
the hairpin exits near station 137 m with the path ending at 154.2478 m). To
measure the BENCHMARKS post-exit distance on real physics, a surge-measurement
run appends a temporary lab-owned straight asphalt runoff (160 m long, 2 m
overlap, 16 m wide) along the authored exit tangent and extends the
`CalibrationPath` with matching straight samples. At the drift exit the lab
also re-bases its straight axis/start baseline on that tangent so its course
envelope follows the continuation instead of the spawn heading. The runoff
carries no bay or section metadata, is freed with the laboratory, changes no
car or motor coefficient, and the authored fixture segment still produces the
entire drift and the trigger. The 100 m distance is accumulated from committed
road-plane positions because the hairpin exit reverses direction relative to
the spawn axis.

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
project directory without Git metadata), replaces the archived
`tools/handling_comparison/` with the inspected live owned directory, stages
private `HOME`/`TMPDIR`/XDG directories, imports, and runs the validator plus
the deliberate failure probe. Every engine call is serialized on
`work/agents/coordinator/godot-test.lock` with `/usr/bin/lockf -k` and bounded
by an outer timeout. It never writes the live checkout's `.godot/` cache.

Exit codes: `0` validator passed and the failure probe exited nonzero with
`"pass":false`; `1` a validator check, output gate or probe expectation failed;
`2` unsafe arguments or an unusable/mismatched engine.

## Output

The validator prints one `HANDLING_COMPARISON_CASE {...}` line per case, then
`HANDLING_COMPARISON_SUMMARY {...}` and `CHECKS_TOTAL=n CHECKS_FAILED=n`, and
exits 0/1. The summary JSON contains, per fixture and per car:

- Grip (`fixtures`): `elapsed_ticks`, `elapsed_time_s`, `crossing_station_m`;
  `grounded_ticks`, `ticks`, `contact_ticks`, `wall_contact_ticks`;
  `max_abs_lateral_error_m`, `max_nearest_distance_m`, `min_station_delta_m`;
  `min_speed_m_s`, `max_speed_m_s`, `final_speed_m_s`;
  `start_ground`/`final_ground` collider identity, `gear_indices_seen`;
  `clean`, `stop_reason`, and the per-run repeat comparison;
  `median_elapsed_time_s` and `stock_spread`.
- Drift (`drift_fixtures`): the window plan (`entry_station_m`,
  `exit_station_m`, `initial_steer_sign`), `runs_per_cell`,
  `paired_runs_completed`, `stock_spread`, and per car
  `sustained_runs`, `median_peak_blend`, `min_sustained_ticks`,
  `median_sustained_ticks`, `median_entry_tick`, `median_exit_tick`,
  `events_seen`, `max_peak_abs_slip_deg`, `drift_grip_elapsed_ratio`,
  `coefficient_heading_delta_rad`, `coefficient_velocity_delta_m_s`,
  `coefficient_corner_heading_delta_rad`,
  `coefficient_corner_velocity_delta_m_s`, `coefficient_corner_elapsed_ratio`,
  `coefficient_corner_time_ratio`, `coefficient_corner_time_ratio_deviation`,
  `worst_repeat_time_diff_s`, `drift_refusals_worst`, and the
  `control_clean`/`control_sustained_reached`/`control_peak_blend`/
  `control_final_phase` negative-control fields. Measurements also record
  `<fixture>_<car>_elapsed_ratio_deviation`,
  `<fixture>_<car>_elapsed_ratio_tick_noise`,
  `<fixture>_<car>_coefficient_corner_exit_ticks`,
  `<fixture>_<car>_coefficient_corner_time_ratio_noise`,
  `<fixture>_<car>_coefficient_heading_delta_rad`,
  `<fixture>_<car>_coefficient_velocity_delta_m_s`,
  `<fixture>_<car>_coefficient_corner_heading_delta_rad`,
  `<fixture>_<car>_coefficient_corner_velocity_delta_m_s`,
  `<fixture>_<car>_steering_heading_delta_rad`,
  `<fixture>_<car>_steering_velocity_delta_m_s`,
  `<fixture>_<car>_total_corner_heading_delta_rad`,
  `<fixture>_<car>_total_corner_velocity_delta_m_s` and the derived
  `<fixture>_<car>_drift_target_speed_m_s` (`drift_per_s * corner_radius`).
- Slip (`slip_fixtures`): the window plan (`entry_station_m`,
  `exit_station_m`, `initial_steer_sign`, `target_slip_deg`),
  `runs_per_cell`, `stock_spread`, and per car `runs_clean`,
  `sustained_runs`, `median_elapsed_time_s`, `worst_repeat_time_diff_s`,
  `median_sustained_ticks`, `min_sustained_ticks`, `median_entry_tick`,
  `median_exit_tick`, `sustained_slip_min_deg`, `sustained_slip_median_deg`,
  `sustained_slip_max_deg`, `sustained_abs_slip_min_deg`,
  `sustained_abs_slip_median_deg`, `sustained_abs_slip_max_deg`,
  `useful_slip_ticks`, `sustained_useful_slip_ticks`,
  `median_grounded_ticks`, `median_contact_ticks`,
  `median_wall_contact_ticks`, `band_held`, the
  `control_clean`/`control_sustained_reached`/`control_peak_blend`/
  `control_final_phase`/`control_band_held` negative-control fields, and the
  derived `<fixture>_<car>_slip_target_speed_m_s`
  (`drift_per_s * corner_radius`) measurement. The schedule version is
  reported as `controller_version` and is currently `2.0.0`.
- Surge (`surge_fixtures`): the window plan, `runs_per_cell`,
  `deltas_m_s`, `measurement_distance_m`, `sample_offsets_s`, the runoff
  description, `surge_on_stock_spread`, and per car one leg per delta with
  `median_exit_tick`, `median_next_100m_time_s`,
  `median_next_100m_time_values_s`, `median_speed_at_0_5_s_m_s`,
  `median_speed_at_1_0_s_m_s`, `median_speed_at_2_0_s_m_s`,
  `median_cumulative_grant_at_*`, `min_surge_triggers`,
  `worst_surge_triggers`, `worst_drift_refusals`,
  `worst_repeat_time_diff_s` and `all_runs_clean`. Measurements also record
  `<fixture>_<car>_surge_off_next_100m_time_s`,
  `<fixture>_<car>_surge_on_next_100m_time_s`,
  `<fixture>_<car>_surge_next_100m_time_gain_s`,
  `<fixture>_<car>_surge_{off,on}_speed_at_{0_5,1_0,2_0}_s_m_s`,
  `<fixture>_<car>_surge_speed_gain_at_{0_5,1_0,2_0}_s_m_s`,
  `<fixture>_<car>_surge_candidate_{0_5,1_5}_next_100m_time_s`,
  `<fixture>_<car>_surge_candidate_{0_5,1_5}_next_100m_time_gain_s` and
  `<fixture>_surge_on_stock_spread`.

The deliberate probe prints `HANDLING_COMPARISON_FAILURE_PROBE {...}` with
`"pass":false` and exits 3.

## Cases

| Case | Coverage |
| --- | --- |
| `authored_car_mapping` | three starter recipes parse, map through `HandlingRecipeMapper`, and produce a valid `MotorTuning` whose fields equal the authored values exactly |
| `sweeper_grip_comparison` | ten clean real runs per car over the authored sweeper, repeat comparison, stock spread |
| `hairpin_grip_comparison` | ten clean real runs per car over the authored hairpin, repeat comparison, stock spread |
| `sweeper_drift_comparison` | ten clean drift-schedule runs per car, SUSTAINED reached with peak blend at the sustained value, a half-second minimum sustain per run, handbrake entry, recovery plus grip restore, zero drift refusals, repeat comparison, a disabled-schedule control with no SUSTAINED tick, a grip-copied-tuning control whose committed corner-exit heading/velocity and sub-tick crossing time differ from the authored-tuning run beyond deterministic noise, an elapsed-ratio report for the finish line, and ten clean grip/drift pairs |
| `hairpin_drift_comparison` | the same drift coverage over the authored hairpin |
| `sweeper_slip_comparison` | ten clean slip-schedule runs per car, SUSTAINED reached, handbrake entry, recovery plus grip restore, zero refusals, repeat comparison, the per-car sustained slip min/median/max, useful-slip count, entry/exit ticks, elapsed time, grounded/contact/wall ticks, the band-held report, and a disabled-controller control that does not hold the band |
| `hairpin_slip_comparison` | the same slip coverage over the authored hairpin |
| `sweeper_surge_comparison` | ten clean paired surge-off and surge-on drift runs per car plus 0.5/1.5 m/s candidate legs, exit tick from the drift/surge telemetry, exit speed at 0.5/1/2 s, elapsed time over the next 100 m, zero-delta trigger control, cumulative-grant check, repeat comparison, on-minus-off deltas and the surge-on stock spread |
| `hairpin_surge_comparison` | the same surge coverage over the authored hairpin |
| `stock_spread_report` | per-fixture grip spread and the equal-weight mean-of-medians mixed grip spread, with the documented 5% flag |
| `mapping_refusal_control` | a corrupted 1.0.0 recipe is refused by the committed mapper with diagnostics |

## Measured results

Five recorded runs of this laboratory exist. All used the pinned
`4.7.2.stable.official.ed1daf0bf` editor and the real Jolt backend, ten clean
runs per car per fixture, the `fixture_entry_speed_as_constant_target`
profile, and the station-0-to-finish-station section.

### First run (commit `be825d6`, recorded in `3aa24da`)

With the authored provisional `handling.drag.aerodynamic` values
(0.30/0.35/0.40), interpreted by the real motor's quadratic drag model, the
cars settled at 4.68/4.48/3.98 m/s (Sparrow/Comet/Slidewinder) instead of
their declared 212/222/230 km/h. Result: 111 checks passed, stock spread
**17.99% sweeper** and **18.19% hairpin** against the 5% aim. This run had no
drift leg.

### Second run (after the M1.7 drag reconciliation)

`handling.drag.aerodynamic` was derived per car from its declared top speed
and authored acceleration curve under the real motor model
(`(a_top - drag_rolling) / v_top^2`); see
[`docs/evidence/m17-drag-reconciliation-20261128.md`](../../docs/evidence/m17-drag-reconciliation-20261128.md).
The recipes now validate in both checker modes, bake through the committed
baker, and settle at 211.91/221.87/229.85 km/h on the real motor.

Validator exit 0, `CHECKS_TOTAL=111 CHECKS_FAILED=0`, 6/6 cases passed, and
the deliberate failure probe exited 3 with `"pass":false`. Per case:
`authored_car_mapping` 56 checks, `sweeper_grip_comparison` 20,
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

### Third run (drift leg added; frozen source archive `5d0b005` plus the owned `tools/handling_comparison/` overlay)

The validator ran seven cases with **216 checks, 0 failed**, exit 0, and the
deliberate failure probe exited 3 with `"pass":false` and one deliberate
failure. Per case: `authored_car_mapping` 56, `sweeper_grip_comparison` 20,
`hairpin_grip_comparison` 20, `sweeper_drift_comparison` 54,
`hairpin_drift_comparison` 54, `stock_spread_report` 9,
`mapping_refusal_control` 3. The engine reported no script errors.

Each fixture ran ten clean drift-schedule runs per car and one clean
disabled-schedule control run per car. Every drift run reached
`DRIFT_ENTRY_HANDBRAKE`, promoted to `DRIFT_SUSTAINED`, exited through
`STEERING_UNWIND_RECOVERY` and restored `GRIP`, with zero drift refusals and a
worst repeat difference of 0.0 s. Every control run stayed in `GRIP` with peak
blend 0.0 and no SUSTAINED tick. All sixty drift runs were clean (no contacts,
no wall contacts, every tick grounded, lateral error within the 6 m half
width).

| Fixture | Car | Grip median (s) | Drift median (s) | Drift/grip ratio | Peak blend | Sustained ticks (min/median) | Entry tick | Exit tick | Max abs slip (deg) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Sweeper | Comet | 9.6333 | 9.6333 | 1.000000 | 1.0 | 402 / 402 | 92 | 506 | 0.000011 |
| Sweeper | Sparrow | 9.6167 | 9.6167 | 1.000000 | 1.0 | 402 / 402 | 92 | 506 | 0.000015 |
| Sweeper | Slidewinder | 9.6333 | 9.6333 | 1.000000 | 1.0 | 403 / 403 | 92 | 507 | 0.000017 |
| Hairpin | Comet | 8.2500 | 8.2333 | 0.997980 | 1.0 | 338 / 338 | 85 | 435 | 0.000015 |
| Hairpin | Sparrow | 8.2500 | 8.2333 | 0.997980 | 1.0 | 338 / 338 | 85 | 435 | 0.000015 |
| Hairpin | Slidewinder | 8.2500 | 8.2333 | 0.997980 | 1.0 | 337 / 337 | 86 | 435 | 0.000018 |

| Drift-leg spread | Value |
| --- | --- |
| Sweeper | 0.1733% |
| Hairpin | 0.0000% |
| Combined equal-weight mean of medians | 0.0934% |

### Fourth run (surge measurement added; frozen source archive `91247cc` plus the owned `tools/handling_comparison/` overlay)

Command (private `TMPDIR` under the ignored `work/` tree, pinned editor,
ten runs per cell):

```sh
env TMPDIR=<job-dir>/scratch/tmp timeout 1500 \
  sh tools/handling_comparison/run_validation.sh \
  --godot /opt/homebrew/bin/godot --timeout 1200 --outer-timeout 1400 \
  --log <job-dir>/handling_comparison.log \
  --summary-out <job-dir>/handling_comparison_summary.json --runs 10
```

The validator ran **ten cases with 457 checks, 0 failed**, exit 0, and the
deliberate failure probe exited 3 with `"pass":false` and one deliberate
failure. Per case: `authored_car_mapping` 68,
`motor_drift_coefficient_probe` 33, `sweeper_grip_comparison` 20,
`hairpin_grip_comparison` 20, `sweeper_drift_comparison` 63,
`hairpin_drift_comparison` 63, `sweeper_surge_comparison` 89,
`hairpin_surge_comparison` 89, `stock_spread_report` 9,
`mapping_refusal_control` 3. The eight pre-surge cases keep exactly their
previous check counts. Wall time was about 211-247 s on this host across two
repetitions; a second process reproduced every surge number exactly.

Every surge run was clean (no contacts, no wall contacts, every tick
grounded, lateral error within the runoff half width) with a worst repeat
difference of 0.0 s. Every off leg recorded zero surge triggers; every
on/candidate leg recorded exactly one trigger and its cumulative grant reached
the configured delta by two seconds.

Sweeper (drift exit tick 506/506/507 for Comet/Sparrow/Slidewinder):

| Car | Off 100 m (s) | On 100 m (s) | On-off gain (s) | 0.5 m/s gain (s) | 1.5 m/s gain (s) | Speed off/on at 0.5 s (m/s) | Speed off/on at 2.0 s (m/s) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Comet | 3.363828 | 3.349328 | 0.014500 | 0.005966 | 0.016693 | 29.7280 / 30.2248 | 29.7279 / 29.7365 |
| Sparrow | 3.361748 | 3.346196 | 0.015552 | 0.006923 | 0.017349 | 29.7464 / 30.2317 | 29.7464 / 29.7471 |
| Slidewinder | 3.367545 | 3.352408 | 0.015137 | 0.005953 | 0.018064 | 29.6953 / 30.2300 | 29.6953 / 29.7096 |

Hairpin (drift exit tick 435 for all three cars):

| Car | Off 100 m (s) | On 100 m (s) | On-off gain (s) | 0.5 m/s gain (s) | 1.5 m/s gain (s) | Speed off/on at 0.5 s (m/s) | Speed off/on at 2.0 s (m/s) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Comet | 5.633218 | 5.585642 | 0.047577 | 0.032086 | 0.049115 | 17.7536 / 18.2486 | 17.7488 / 17.9720 |
| Sparrow | 5.633144 | 5.579529 | 0.053614 | 0.039472 | 0.055997 | 17.7489 / 18.2379 | 17.7492 / 18.0084 |
| Slidewinder | 5.633383 | 5.591147 | 0.042236 | 0.026293 | 0.045748 | 17.7534 / 18.2465 | 17.7474 / 17.9253 |

Surge-on stock spread over the 100 m medians: **0.1856% sweeper** and
**0.2082% hairpin**. All six on/off pairs are faster with the surge on, so
the acceptance direction holds for every car on both fixtures. The candidate
gains rise monotonically from 0.5 to 1.5 m/s with diminishing returns; M1 can
choose the smallest useful candidate from these numbers. Read the controller
caveat in Limits: the calibration follower's constant target speed brakes
above the target, which suppresses part of the added surge speed.

The drift leg disables the surge and records the per-car drift/grip elapsed
ratios with their 60 Hz tick-noise bounds in the summary JSON. The authored
drift coefficients do change the motor response (the `coefficient_response`
checks compare the authored tuning against a grip-copied control), but the
scheduled steering law tracks the path rather than holding a real slip angle,
so this is not drift/grip parity and not the 12-40 degree useful-slip band.

Mutation control: lowering only the schedule's `STEER_LEVEL` from 0.6 to 0.1
left the drift leg below the model's 0.5 entry-steer condition and failed 15
checks in each drift case (30 of 216 total), so the new assertions demonstrably
bite. The disabled-schedule control above is the separate expected-negative
run that passes.

### Fifth run (slip leg added, pre-tuning; frozen source archive `eb6d574` plus the owned `tools/handling_comparison/` overlay)

> History only. This run predates the M1.3 drift-slip tuning pass and the
> lateral-grip motor behavior it was measured against; its zero-slip result is
> superseded by the sixth run below.

Command (private `TMPDIR` under the ignored `work/` tree, pinned editor, ten
runs per cell):

```sh
env TMPDIR=<job-dir>/scratch/tmp timeout 1500 \
  sh tools/handling_comparison/run_validation.sh \
  --timeout 1200 --outer-timeout 1400 \
  --log <job-dir>/handling_comparison.log \
  --summary-out <job-dir>/handling_comparison_summary.json --runs 10
```

The validator ran **twelve cases with 557 checks, 0 failed**, exit 0, and the
deliberate failure probe exited 3 with `"pass":false`, 124 checks and two
deliberate failures. Per case: `authored_car_mapping` 68,
`motor_drift_coefficient_probe` 33, `sweeper_grip_comparison` 20,
`hairpin_grip_comparison` 20, `sweeper_drift_comparison` 63,
`hairpin_drift_comparison` 63, `sweeper_slip_comparison` 50,
`hairpin_slip_comparison` 50, `sweeper_surge_comparison` 89,
`hairpin_surge_comparison` 89, `stock_spread_report` 9,
`mapping_refusal_control` 3. The ten pre-surge cases keep exactly their
previous check counts.

All sixty slip runs were clean, grounded every tick, with zero contact and
zero wall-contact ticks and a worst repeat difference of 0.0 s. Every run
reached `DRIFT_ENTRY_HANDBRAKE`, promoted to `DRIFT_SUSTAINED`, exited through
`STEERING_UNWIND_RECOVERY` and restored `GRIP`. The disabled-controller
control stayed in `GRIP` with peak blend 0.0 and did not hold the band.

| Fixture | Car | Median elapsed (s) | Sustained ticks | Entry/exit tick | Median abs slip (deg) | Max abs slip (deg) | Useful-slip ticks | Band held |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Sweeper | Comet | 9.6333 | 402 | 92 / 506 | 0.0000092 | 0.0000198 | 0 | no |
| Sweeper | Sparrow | 9.6167 | 402 | 92 / 506 | 0.0000018 | 0.0000147 | 0 | no |
| Sweeper | Slidewinder | 9.6333 | 403 | 92 / 507 | 0.0000055 | 0.0000184 | 0 | no |
| Hairpin | Comet | 8.2333 | 338 | 85 / 435 | 0.0000062 | 0.0000239 | 0 | no |
| Hairpin | Sparrow | 8.2333 | 338 | 85 / 435 | 0.0000031 | 0.0000123 | 0 | no |
| Hairpin | Slidewinder | 8.2333 | 337 | 86 / 435 | 0.0000031 | 0.0000215 | 0 | no |

The slip schedule's elapsed times and stock spreads match the drift leg
(sweeper 0.1733%, hairpin 0.0000%); the bounded overlay does not change the
committed trajectory measurably. The pure-motor probe in `failure_probe.gd`
commanded the slip schedule from a zero-slip state for 120 ticks and
recorded a mean absolute slip of `2.51e-6` degrees and a maximum of
`9.93e-6` degrees, then deliberately asserted the 12 degree band was held.

### Sixth run (M1.3 drift-slip tuning; private plain project copy with the tuned recipes and schedule overlay)

The recipes carry `handling.lateral_damping.drift_per_s = 0.28` for all three
starters, derived as `v/R` at the operating speeds 33.6 m/s (sweeper,
`R = 120 m`) and 8.4 m/s (hairpin, `R = 30 m`). The drift and slip schedules
receive those speed setpoints. The validator ran from a private plain project
copy under the ignored `work/` tree (no Git metadata, so the runner used its
plain-copy staging path) with the live `tools/handling_comparison/` overlay,
ten runs per cell:

```sh
env TMPDIR=<job-dir>/scratch/tmp HOME=<private> XDG_CACHE_HOME=<private> \
  XDG_CONFIG_HOME=<private> XDG_DATA_HOME=<private> \
  timeout -k 5 1700 sh tools/handling_comparison/run_validation.sh \
  --project <job-dir>/final_stage --godot /opt/homebrew/bin/godot \
  --lock work/agents/coordinator/godot-test.lock \
  --timeout 1200 --outer-timeout 1400 \
  --log <job-dir>/validation_runs10.log \
  --summary-out <job-dir>/summary_runs10.json --runs 10
```

The validator ran **twelve cases with 557 checks, 0 failed**, exit 0, and the
deliberate failure probe exited 3 with `"pass":false`, 125 checks and two
deliberate failures. Per-case counts are unchanged from the fifth run. All
sixty slip runs were clean, grounded every tick, with zero contact and zero
wall-contact ticks and a worst repeat difference of 0.0 s; every run reached
`DRIFT_ENTRY_HANDBRAKE`, promoted to `DRIFT_SUSTAINED`, exited through
`STEERING_UNWIND_RECOVERY` and restored `GRIP`. The disabled-controller
control stayed in `GRIP` with peak blend 0.0 and did not hold the band.

| Fixture | Car | Median elapsed (s) | Sustained ticks | Median abs slip (deg) | Min abs slip (deg) | Max abs slip (deg) | Useful-slip ticks | Band held |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Sweeper | Comet | 8.5333 | 335 | 19.564 | 1.124 | 22.882 | 316 | yes |
| Sweeper | Sparrow | 8.5667 | 333 | 19.553 | 0.000 | 23.087 | 314 | yes |
| Sweeper | Slidewinder | 8.5333 | 336 | 19.571 | 0.696 | 22.603 | 317 | yes |
| Hairpin | Comet | 17.9333 | 684 | 19.719 | 0.366 | 22.902 | 667 | yes |
| Hairpin | Sparrow | 18.0000 | 688 | 19.721 | 1.038 | 23.175 | 672 | yes |
| Hairpin | Slidewinder | 17.9500 | 687 | 19.666 | 0.000 | 22.810 | 669 | yes |

The signed slip minimum in each row is an establishment transient inside the
sustained phase; the acceptance metric is the median absolute slip, which is
inside 12-40 degrees for every car on both fixtures, and every run sustains far
more than the 30-tick minimum. The stock spreads remain within the documented
5% aim: grip 0.1733% sweeper and 0.0000% hairpin (combined 0.0933%), drift
0.1931% sweeper and 0.1976% hairpin, surge-on 0.0270% sweeper and 0.0273%
hairpin.

Drift-leg results at the sustained-drift speed setpoint (target speed in the
right column):

| Fixture | Car | Drift median (s) | Grip median (s) | Drift/grip ratio | Peak blend | Sustained ticks | Max abs slip (deg) | Target speed (m/s) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Sweeper | Comet | 8.6500 | 9.6333 | 0.8979 | 1.0 | 359 | 8.511 | 33.6 |
| Sweeper | Sparrow | 8.6500 | 9.6167 | 0.8995 | 1.0 | 359 | 8.624 | 33.6 |
| Sweeper | Slidewinder | 8.6333 | 9.6333 | 0.8962 | 1.0 | 358 | 6.776 | 33.6 |
| Hairpin | Comet | 16.8833 | 8.2500 | 2.0465 | 1.0 | 757 | 13.094 | 8.4 |
| Hairpin | Sparrow | 16.9000 | 8.2500 | 2.0485 | 1.0 | 757 | 14.241 | 8.4 |
| Hairpin | Slidewinder | 16.8667 | 8.2500 | 2.0444 | 1.0 | 755 | 13.220 | 8.4 |

The authored coefficients still reach the motor: the grip-copied controls
remain clean sustained drifts and the committed final/corner state deltas
exceed the deterministic repeat tolerance. The elapsed ratios now include the
speed-setpoint change, so they are not comparable to the earlier entry-speed
runs; the sweeper drift leg is faster than grip because it targets 33.6 m/s,
and the hairpin drift leg is slower because it targets 8.4 m/s.

Surge-leg results (drift-exit tick; off/on next-100 m medians; gain;
0.5/1.5 m/s candidate gains; speed at 0.5 s and 2.0 s off/on):

| Fixture | Car | Exit tick | Off 100 m (s) | On 100 m (s) | Gain (s) | 0.5 m/s gain (s) | 1.5 m/s gain (s) | v0.5 off/on (m/s) | v2.0 off/on (m/s) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Sweeper | Comet | 456 | 2.982974 | 2.978983 | 0.003991 | 0.001888 | 0.006015 | 33.5234 / 33.7380 | 33.5234 / 33.5234 |
| Sweeper | Sparrow | 456 | 2.983109 | 2.978795 | 0.004314 | 0.002137 | 0.006511 | 33.5277 / 33.7647 | 33.5277 / 33.5277 |
| Sweeper | Slidewinder | 455 | 2.983679 | 2.979599 | 0.004080 | 0.001870 | 0.006350 | 33.5157 / 33.7470 | 33.5157 / 33.5157 |
| Hairpin | Comet | 879 | 11.968753 | 11.940686 | 0.028067 | 0.018627 | 0.036867 | 8.3499 / 8.6139 | 8.3573 / 8.3813 |
| Hairpin | Sparrow | 879 | 11.969295 | 11.937423 | 0.031872 | 0.021385 | 0.040038 | 8.3578 / 8.6310 | 8.3599 / 8.3946 |
| Hairpin | Slidewinder | 877 | 11.969636 | 11.940484 | 0.029152 | 0.019113 | 0.038420 | 8.3574 / 8.6455 | 8.3567 / 8.3750 |

Every off leg recorded zero surge triggers; every on/candidate leg recorded
exactly one trigger and its cumulative grant reached the configured delta by
two seconds. Every on/off pair is faster with the surge on. The pure-motor
probe commanded a sustained full lock from a zero-slip state for 120 ticks
and recorded a mean absolute slip of `75.44` degrees and a maximum of `89.23`
degrees; its two deliberate false assertions (authored yaw gain and damping
equal to 0.0) failed as required.

## Limits

- One pinned local engine and backend; no cross-host or cross-version claim.
- The motor kernel carries the optional `yaw_gain_drift` and
  `lateral_damping_drift_per_s` fields, DriveLab forwards the phase blend and
  stability factor, and this comparison maps the authored drift coefficients
  into those slots. The tuned coefficient and speed setpoints make the lab
  schedules hold the useful-slip band on these two authored corners; that is
  a property of this laboratory's operating points, not a product handling
  claim. The schedules remain test scaffolding: there is no production
  `scripted_drift` controller in `src/`, `useful_slip` is telemetry only and
  gates nothing, and the surge top-speed cap is still unimplemented. The
  comparison does not claim M1.3/M1 acceptance.
- The tuned `drift_per_s = v / R` relation ties each fixture's sustained-drift
  operating speed to its corner radius. The drift and slip legs therefore run
  at 33.6 m/s (sweeper) and 8.4 m/s (hairpin), not the authored entry speeds.
  Drift/grip elapsed ratios and surge numbers from this tuning pass are not
  comparable to the earlier entry-speed runs. A release-relevant measurement
  should confirm the intended operating speeds and repeat the surge record on
  a course with at least a 100 m authored exit straight.
- `grounded_ticks` is the committed `CarState.grounded` flag, which the M1.1
  motor slice carries unchanged; the lab also probes the authored terrain
  collider at the start and after the finish, but it does not re-evaluate
  ground contact every tick. The finish probe tries several points up to
  1.5 m behind the hull because the crossing tick can overshoot the authored
  road end by up to one tick of travel; the lateral-error, station and
  contact gates still apply.
- The first run's authored provisional drag coefficients were inconsistent
  with the real motor's quadratic drag model and limited the cars to roughly
  4-5 m/s. The M1.7 drag reconciliation derived per-car coefficients from the
  declared top speed and acceleration curve
  ([evidence record](../../docs/evidence/m17-drag-reconciliation-20261128.md));
  the current recipes settle at 211.91/221.87/229.85 km/h on the real motor.
  The remaining times are controller-limited, not drag-limited.
- The measured section is station 0 to the authored finish station. It is not
  a lap, a race, or a mixed-course benchmark.
- The surge leg cannot fit inside either compact authored fixture: both end
  before 100 m past the drift exit. Its 100 m record uses real DriveLab physics
  on a temporary lab-owned straight asphalt runoff appended along the authored
  exit tangent, plus a matching straight extension of the calibration path and
  a re-based laboratory course axis at the exit. That runoff is test
  scaffolding, not authored fixture content, and no `src/`, fixture, car or
  motor file changes with it. A release-relevant surge measurement should be
  repeated on a course whose authored exit straight is at least 100 m long.
- The surge 100 m time is accumulated committed road-plane travel since the
  exit position, interpolated inside the crossing tick; it is not the
  DriveLab straight-axis station, because the hairpin exit reverses direction
  relative to its spawn axis. Exit speeds are exact committed samples at
  0.5/1/2 s after the exit tick.
- The grip leg uses the calibration follower's constant fixture-entry
  target. The drift and slip legs override throttle/brake with the derived
  sustained-drift speed setpoint, so when the surge pushes the car above that
  setpoint the controller removes the excess (the sweeper on/off speeds at
  2.0 s are equal). The recorded post-exit speed and 100 m gains therefore
  understate the raw kernel grant (the cumulative grant reaches the full
  configured delta). This is a controller-limited comparison, not an
  open-throttle acceleration measure.
- The design's surge top-speed cap ("capped at the car's ordinary upgraded top
  speed", `docs/GAME_DESIGN.md:31`) is not implemented in the motor kernel or
  the DriveLab trigger. The measurement runs far below the settled top speed,
  so the cap is not exercised; it is a deferred integration item for M1.3
  acceptance.
- The stock spread here is a two-fixture equal-weight mean of medians, not the
  full BENCHMARKS mixed-course benchmark.
- No `src/` file is modified by this lab.

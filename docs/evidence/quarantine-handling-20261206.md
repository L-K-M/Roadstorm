# Quarantined handling and physics labs, 2026-12-06

Status: **lab repair and one lab retirement, no product change.** Four labs in
the `quarantine` tier of `tools/ci/labs.list` failed on `main`. All four
failures are stale expectations: deliberate product changes that the labs were
not updated for. No `src/`, scene, recipe, fixture or motor file changed, so
handling and race traces cannot have moved. Three labs now pass:
`car_content_mapping` and `calibration_hairpin_sustained` move to `fast`,
`wall_impact` to `extended` because of a pre-existing intermittent Jolt
warning (see its section). `handling_comparison` is retired with a
side-by-side check list. After review round 1, `calibration_hairpin_sustained`
also carries the retired lab's no-handbrake drift controls, full-blend check
and repeat check on the product tuning, for the three starters on the sweeper
and hairpin.

Source state: the diagnosis and bisects used plain `git archive` snapshots of
shared `main` at `0d73387`; the delivered diff and the round-2 verification
are against `8f8eaf8` (`0d73387..8f8eaf8` touches none of the files this
change edits except other labs' rows in `tools/ci/labs.list`, and no handling,
motor, recipe or fixture file). Pinned Godot
`4.7.2.stable.official.ed1daf0bf`, Jolt, fixed 60 Hz, headless, macOS arm64.
Older commits were bisected from separate `git archive` snapshots, each with
its own project name. Logs and snapshots are under the ignored
`work/agents/quarantine-handling/`.

## Summary

| Lab | Broke at | Classification | Change | Before (0d73387) | After | Tier |
| --- | --- | --- | --- | --- | --- | --- |
| `car_content_mapping` | `e9729b2` | stale expectation | field list and friction checks updated | 416 checks, 12 failed | 634, 0 failed | fast |
| `wall_impact` | `e066ea2` | stale expectation | three real-Jolt case rows re-measured | 1,258 checks, 25 failed | 1,407, 0 failed | extended |
| `handling_comparison` | `e9729b2`, `1c6a1b7` | stale design premise | retired, not registered | 557 checks, 107 failed | not run | none |
| `calibration_hairpin_sustained` | `e9729b2` | stale expectation | product tuning, J39 drift controller; adds no-handbrake controls | 110 checks, 14 failed | 386, 0 failed | fast |

Before counts are from `ci.sh labs --tier quarantine --filter <id>` on an
unmodified `0d73387` copy and equal the registry's recorded counts on
`d85e97e`. After counts are from the same runner on the patched `8f8eaf8`
copy, twice each, with identical check results (on `0d73387` one `wall_impact`
run was failed by the runner on a Jolt warning; see below).

## car_content_mapping

**Root cause.** `tools/car_content_lab/validate_mapping.gd` was written in
`3f08a7e` (2026-12-03 07:55) with a 13-entry `MOTOR_FIELDS` list and checked
`to_motor_tuning_fields().size() == 13`. The same day, `e9729b2` ("Calibrate
starter grip and drift recipes", J25) added the opt-in J07 friction group to
`HandlingDefinition` and its motor projection: eight fields
(`lateral_accel_grip_m_s2`, `lateral_accel_drift_m_s2`,
`understeer_scrub_m_s2`, `drift_rotation_base`, `drift_rotation_steer_gain`,
`drift_rotation_throttle_gain`, `drift_rotation_min`,
`stability_slip_ceiling_deg`). The projection now has 21 fields
(`docs/evidence/wave3-j25-20261203.md`, "Units and mapping").

**Bisect.** `fa380d3` (parent of `e9729b2`): 416 checks, 0 failed.
`e9729b2`: 416 checks, 12 failed ("motor field count", every car).

**Change.** `MOTOR_FIELDS` lists all 21 fields, so the count check and the
per-field presence checks cover the friction group. New checks follow the J25
contract: a recipe that authors `lateral_grip` and `drift.rotation` (the three
starters) must project finite values equal to the authored ones; a recipe that
omits them (the nine new cars) must keep the inert legacy values (both limits
`INF`, scrub 0, rotation base 1, gains 0, min 1, ceiling 180). A new negative
control proves that a half friction group is refused with the
`missing-friction-group` diagnostic. No check was removed or loosened.

**Result.** 634 checks, 0 failed, under 1 s.

## wall_impact

**Root cause.** The three real-Jolt cases replay specific scenarios from the
independent reviewer's sweep (speed, heading, steer and throttle from a shared
start before a straight wall) and pin measured witnesses: tick numbers, plane
insets and severities. They were measured on the motor before `e066ea2` ("Give
the motor lateral grip so drift slip exists", 2026-11-30), which rebuilt the
velocity rigidly in the nose frame with exponential lateral damping. Since
`e066ea2` the velocity lags the nose and turns toward it at a bounded rate.
The same scenario parameters now take different paths: the 0.6 m narrow-wall
runs and two 1.2 m rows never touch the wall end (0 witnesses), the 35 m/s
wall-end row reaches the corner at different insets, and the 35 m/s, steer +1
flat-wall row rebounds and re-contacts 8 ticks later after yawing about
9 degrees, so its second local normal legitimately differs from the first.
The body lab was reconciled for the same change in `2301e3f`; this lab was
not.

**Bisect.** `49d60a1` (last lab change) and `b48b3a8` (parent of `e066ea2`):
1,527 checks, 0 failed. `e066ea2`: 1,258 checks, 25 failed. The case result
lines on `e066ea2` and `0d73387` are byte-identical, so nothing after
`e066ea2` contributes.

**Not a producer regression.** `src/simulation/wall_impact_producer.gd` did
not change. A new sweep tool, `tools/wall_impact_lab/scenario_sweep.gd`, runs
the lab's own scenario over a grid and prints every witness. Over 18,944
scenarios and 102,138 real-Jolt witnesses on 0.6 m, 1.2 m and 60 m walls
(speeds 2-35 m/s, headings 0-1.1 rad, steer -1 to 1, throttle 0-1, three
initial-velocity conventions and lateral start offsets), no witness had a
clearly dominant (axis margin above 0.25), sign-compatible response normal
that disagreed with the published region. The deepest point-rule disagreement
reached normalized plane distances of 0.0370 in X and 0.0284 in Z, inside the
0.04 corner band, comparable to the reviewer's 0.0374 and 0.0259. The three
initial-velocity conventions were the lab's straight `(0, speed)`, along the
nose at `speed`, and along the nose at `speed * cos(heading)` (9,772,
4,786 and 4,386 of the scenarios); the scratch sweep driver had all three, and after review round 1
the committed tool has them too (`--velocity=straight|nose|nose_cos`). A
`nose_cos` run of the committed tool on `8f8eaf8` reproduced the scratch
sweep's witnesses for the same rows exactly (1.2 m wall, 8 m/s, heading 0.3,
steer -1, throttle 0 and 1: 8 and 21 witnesses).

**Change.** Each failing row was re-selected from the sweep with every
structural check kept and the original tolerances unchanged; the pinned
values are the new measurements.

| Case | Old row | New row | Selection |
| --- | --- | --- | --- |
| nonzero heading | v35, h 1.1, steer +1 | v30, h 1.1, steer +1 | same heading, steer and throttle; one first hit on tick 4 with the old row's exact local normal (0.934434, 0.356136), severity 28.349 m/s |
| narrow wall end | v20, h 0.785, steer -1, throttle 0 and 1 | v26, h 0.58, throttle 0; v29, h 0.56, throttle 1 | 11 of the 2,890 distinct straight-convention 0.6 m sweep rows without start offset meet every check of the case (one edge in the corner band deeper than 0.025 m, at least 3 preceding LEFT, genuine FRONT next tick); v29 h 0.56 is the only one with throttle 1. For throttle 0, v27 h 0.58 has the longest preceding run (22 LEFT) but its edge inset is 0.02510 m, 0.1 mm above the case's 0.025 m floor; v26 h 0.58 has the next longest (20) with 1.1 mm of margin |
| 1.2 m material | v35, h 0.9, steer -1, throttle 1 | v25, h 0.7, steer -1, throttle 0 | ticks 9-11 LEFT, genuine FRONT at 12; focus 11 is a point-rule FRONT witness with a clearly left normal at 9.822 m/s |
| 1.2 m front envelope | v8, h 0.785 | v20, h 0.7 | deepest front-end side-plane disagreement in the sweep, 0.0308 normalized |
| 1.2 m rear envelope | v8, h 0.3, steer +1, throttle 1 | v10, h 0.1, steer +1, throttle 0, start offset (1.475, 3.0) m | no run from the shared start reaches the rear corner any more; starting beside the wall end and steering away swings the rear-left corner in, 0.0332 normalized, zero severity |

Two checks were strengthened: the LEFT, FRONT, LEFT pulse check now scans
every three consecutive witnesses of every 1.2 m stream, adjacent in the
witness stream whether or not their ticks are adjacent, instead of one fixed
window (the round-1 version scanned only literal ticks t, t+1, t+2, so a tick
without contact could hide a pulse); and each 1.2 m focus must be a witness
where the point rule names the end (FRONT or REAR), so the corner band is
what publishes LEFT. The lab README records the new measurements.

**Result.** 1,407 checks, 0 failed, about 1 s. 90 direct runs printed
identical output apart from the warning line below.

**Tier.** In one of two `ci.sh labs --tier fast --filter wall_impact` runs the
runner failed the lab with reason `jolt-warning`, although that run also
printed 1,407 checks and 0 failed. The line is "Jolt Physics job system
exceeded the maximum number of jobs", the open R7 item that
`tools/ci/warnings.allow` deliberately does not accept
(`docs/evidence/jolt-job-warning-2026-11-27.md`). It is not caused by this
change: in direct runs on this host, with other workers loading it, it
appeared in 1 of 90 patched runs, 2 of 90 unmodified `0d73387` runs and 1 of
60 runs at `b48b3a8` (before `e066ea2`). A 1-2% engine-warning failure rate
would make the per-push `fast` tier flaky, so the row goes to `extended`,
where it passed twice through `ci.sh labs`. The extended tier still fails on
the warning, so R7 stays visible there.

## calibration_hairpin_sustained

**Root cause.** The probe (`fa92075`, 2026-11-30) drove Comet through the
DriveLab hairpin with the handling comparison's slip schedule and a tuning
built from 13 hand-copied motor fields. The schedule's sustained speed
setpoint was drift lateral damping times corner radius, because the motor
then turned the travel direction at exactly the drift damping rate
(0.28 rad/s x 30 m = 8.4 m/s). `e9729b2` recalibrated Comet to the J07 model
(`docs/evidence/m1-handling-model-decision-20261203.md`, problem 3;
`docs/evidence/wave3-j25-20261203.md`): drift damping 3.0 rad/s, yaw gains
0.12 rad/m, plus the friction group. The setpoint became 90 m/s, and the
13-field tuning has no friction limits, so the 3.0 rad/s alignment removed all
slip: the drift line reached SUSTAINED with 0 degrees of slip at full throttle
and left the road at tick 124.

**Bisect.** `fa380d3`: 109 checks, 0 failed. `e9729b2`: 110 checks, 14 failed
(the same 14 as on `0d73387`).

**Change.**

- The tuning is the Practice projection (`DriveLab.apply_selected_car`):
  `RaceRecipeTuning.from_handling` with the stock top speed as surge cap. New
  identity checks assert every one of the 20 projected scalar fields against
  the typed handling, the two friction limits against the recipe, and that
  the friction model is active.
- The drift line uses the committed J39 drift controller
  (`tools/grip_drift_comparison/style_controller.gd` 1.0.0) on the authored
  centerline with the parameter J39 selected for stock Comet on this hairpin
  (usage 0, a = 8.25 m/s^2; `docs/evidence/grip-drift-comparison-20261206.md`).
  The two slip-plan identity checks were replaced by checks on the
  controller's version, target slip inside the 12-40 degree band, and the J39
  track's origin, length and corner count against the authored path.
- Every drift-line and grip-line check is unchanged: handbrake entry, at
  least 30 sustained ticks in band, at least 90% of sustained ticks in band,
  median in band, grip restored, final slip realigned, exit speed retained,
  grounded every tick, no contacts, inside the road half width, finish
  reached.
- Added after review round 1, to carry checks of the retired
  `handling_comparison` drift cells onto the product tuning:
  - the drift line must reach peak blend at least 0.99 (the retired
    `peak_blend_at_sustained`);
  - `drift_repeat_agreement`: the drift line runs a second time in the same
    process and must commit an identical per-tick trace (SHA-256 over the
    trace; the retired lab compared elapsed times within 1e-6 s, which is
    also checked);
  - `no_handbrake_controls`: Comet, Sparrow and Slidewinder, each installed
    by Practice's own `DriveLab.apply_selected_car` (checked equal to the J39
    car-setup projection), drive the J39 sweeper and hairpin tracks in their
    DriveLab bays on Jolt with the J39 grip controller at J39's stock grip
    selection (line usage 0.5; a = 14.25, 15.5, 16.5 m/s^2 on the sweeper and
    13.5, 14, 13.25 on the hairpin) and no handbrake. Each control must reach
    the authored finish clean (whole rotated hull on the road, grounded every
    tick, no contact or wall contact) and the drift model must never leave
    GRIP: no entry event, no ENTRY or SUSTAINED tick, peak blend exactly 0,
    final phase GRIP, no refusal. These are the retired `DRIFT_CONTROL`
    assertions (`control_clean`, `control_shows_no_sustained_drift`,
    `control_peak_blend_zero`, `control_stays_in_grip`), with the J39 grip
    controller at the limit in place of the old calibration follower at the
    fixture entry speed.
  - Each control has a forced-drift twin: the same car, fixture and start
    with the J39 drift controller at J39's stock drift selection (usage 0;
    a = 9, 9.75, 8.25 on the sweeper and 8.25, 9, 7.5 on the hairpin), which
    taps the handbrake once. The twin must enter on the handbrake, sustain at
    least 30 ticks, reach peak blend at least 0.99 and recover to GRIP, and
    the control predicate must reject it.

The probe no longer depends on `tools/handling_comparison/`.

**Result.** On `0d73387` before review round 1: 136 checks, 0 failed, about
2 s; 30 direct runs gave identical results apart from the wall-clock
`wall_drive_time_s` field, with no Jolt warning. On `8f8eaf8` with the round-1
additions: 386 checks, 0 failed, about 6 s. Four runs (two direct, two
through `ci.sh labs`) printed identical summaries apart from
`wall_drive_time_s`.

| Fixture | Car | Control s | Control min hull margin m | Twin s | Twin sustained ticks | Twin max slip deg |
| --- | --- | --- | --- | --- | --- | --- |
| sweeper | Comet | 7.267 | 1.42 | 8.200 | 244 | 30.7 |
| sweeper | Sparrow | 7.283 | 1.33 | 8.117 | 238 | 30.4 |
| sweeper | Slidewinder | 7.233 | 1.56 | 8.433 | 256 | 29.9 |
| hairpin | Comet | 6.633 | 1.39 | 7.883 | 291 | 27.8 |
| hairpin | Sparrow | 6.583 | 1.26 | 7.683 | 281 | 27.7 |
| hairpin | Slidewinder | 6.717 | 1.51 | 8.400 | 308 | 25.6 |

Every control stayed in GRIP with peak blend 0 and no entry event, issued no
handbrake and no assisted brake tap, and kept slip at 0.0 degrees. Every twin
entered on the handbrake, reached blend 1.0, recovered to GRIP and was
rejected by the control predicate. Each time is within 0.02 s of the J39
motor-path median for its cell (grip 7.227-7.271 s and 6.582-6.716 s, drift 8.110-8.437 s and
7.676-8.385 s). The drift line reached blend 1.0, and its repeat committed
the identical trace (SHA-256 `54fa5575...7937ab`).

Sensitivity: with the six control runs switched to the drift controller in a
scratch copy (not in the diff), the lab failed 36 checks, six per control
(`no_handbrake_input`, `no_drift_entry_event`, `never_in_drift_entry`,
`never_sustained`, `peak_blend_zero`, `control_predicate_holds`), and exited 1.
Drift line: 7.867 s, median sustained slip 17.4 degrees, 99.0% of 291
sustained ticks in band, maximum centerline error 3.49 m, exit 23.3 m/s. The
J39 motor-path median for the same cell is 7.882 s. The grip line is the
18 m/s calibration follower (8.567 s), so the elapsed-time delta this probe
reports is not a grip-versus-drift pace result; J39 is.

## handling_comparison: retired

**Root cause.** The lab builds its tuning from 13 motor fields without the
J07 friction group, so since `e9729b2` it measures a tuning that no product
path uses. Its scripted drift and slip schedules hold a speed setpoint of
drift damping times corner radius (84-105 m/s on the hairpin and
336-420 m/s on the sweeper for the three starters after `e9729b2`), the
pre-J07 premise. Its motor probe asserts that
the drift yaw gain is below the grip yaw gain, which J25 deliberately dropped
(Comet 0.12 and 0.12, Slidewinder 0.11 grip and 0.13 drift). Its surge legs
expect DriveLab's clean-exit trigger, which `1c6a1b7` (J26,
`docs/evidence/wave3-j26-20261203.md`) put behind route-owned SurgePolicy
qualification unless `controlled_surge_test` is set; the drive lab was
updated in that commit, this lab was not.

**Bisect.** `fa380d3`: 557 checks, 0 failed (309 s). `e9729b2`: 557, 88 failed
(motor probe, hairpin drift, both slip legs, hairpin surge). `e7130bd`
(parent of `1c6a1b7`): the same 88. `1c6a1b7`: 107, the 88 plus the 19
`sweeper_surge_comparison` failures (no trigger, zero grant); the failure list
equals `0d73387`'s.

**Why retire rather than repair.** A repair needs the product tuning, new
drift and slip controllers for the J07 model and controlled surge legs, which
is the J39 laboratory (`tools/grip_drift_comparison/`, `grip_drift_full`,
extended tier), whose README already describes this lab as the older first
measurement. The sweeper grip and drift cases that still pass do so on the
frictionless tuning, so they no longer measure the product. The registry row
is removed with a comment in its place; the files stay, with a retirement
note at the top of the README, so the coordinator can decide on deletion.

**Side-by-side check list.**

| handling_comparison case (checks) | Still valid under J07? | Coverage after retirement |
| --- | --- | --- |
| `authored_car_mapping` (68): recipes parse and map, revision and status, 13 fields exact, tuning valid | yes, but only 13 of 21 fields | `car_content_mapping` (fast): all 12 recipes map, 21 fields present and finite, friction group equal to the recipe or inert; `starter_grip` (fast): projection carries the friction group, every motor field survives a bake round trip; `calibration_hairpin_sustained` (fast): 20 fields exact for Comet |
| `mapping_refusal_control` (3) | yes | `car_content_mapping` negative controls (missing metadata, NaN, unordered curve, half friction group, out-of-envelope car); `starter_grip` partial friction group refused |
| `motor_drift_coefficient_probe` (33) | partly: drift-yaw-below-grip checks are invalid by J25 design | `tests/handling/pure_motor_entry.gd` (`ci.sh test`): blend 0 and 1 endpoints exact, drift retains more lateral velocity than grip, drift rotation monotonic in steer; `starter_grip`: measured drift rotation rates per car |
| sweeper and hairpin grip (20 each) | the checks yes, the tuning no | J39 grip style on both fixtures, three starters, stock and maximum loadout, ten clean paired runs, DriveLab/Jolt cross-check (`grip_drift_full`); `calibration_hairpin_sustained` grip line on Jolt |
| sweeper and hairpin drift (63 each): handbrake entry, sustain, recovery, grip restore, ten clean pairs, spread | the checks yes, the schedule no | J39 drift style: every corner enters, sustains at least 30 ticks and recovers, ten clean pairs, DriveLab/Jolt clean status and elapsed within one tick; `calibration_hairpin_sustained` (fast): Comet hairpin drift line on Jolt, and the forced-drift twins (three starters, both fixtures) enter on the handbrake, sustain at least 30 ticks and recover to GRIP |
| drift cells: full sustained blend (`peak_blend_at_sustained`, at least 0.99) and repeat agreement (`repeat_within_tolerance`, 1e-6 s) | yes | `calibration_hairpin_sustained` (fast): peak blend at least 0.99 on the Comet hairpin drift line and on all six forced-drift twins; `drift_repeat_agreement` requires an identical committed trace on a second Comet hairpin drift line (and elapsed within 1e-6 s). Repeat agreement for the other two starters is not carried |
| drift cells: no-handbrake `DRIFT_CONTROL` (clean, never sustained, peak blend exactly 0, final GRIP; 4 per cell) | yes | `calibration_hairpin_sustained` (fast) `no_handbrake_controls`: three starters through `DriveLab.apply_selected_car`, sweeper and hairpin bays on Jolt, J39 grip controller at J39's stock grip selection, no handbrake: clean with whole hull on the road, no entry event, no ENTRY or SUSTAINED tick, peak blend exactly 0, final GRIP, no refusal; each control's forced-drift twin must be rejected by the same predicate. The old control drove the calibration follower at the fixture entry speed (30 and 18 m/s); the new one drives the limit-seeking grip line instead |
| sweeper and hairpin slip (50 each): useful band held | the checks yes, the schedule no | J39 band check (median 12-40 degrees per corner, at least 30 sustained ticks); `calibration_hairpin_sustained` (at least 90% of sustained ticks in band) |
| sweeper and hairpin surge (89 each): deltas 0/0.5/1/1.5, triggers, grant reaches delta, zero-delta control, next 100 m | yes with the controlled trigger | J39 surge legs at 0/0.5/1/1.5 m/s, clean, trigger on the clean exit, exit speeds and next 100 m; `drive` (fast): grant reaches delta, zero-delta control has no trigger, no retrigger; `tests/handling/drive_lab_surge_qualification.gd`: production qualification |
| `stock_spread_report` (9) | reporting only | J39 per-car tables |
| grip-copied-tuning control in the drift cells | no equivalent fixture run | not carried: with Comet's equal grip and drift yaw gains the control is partly degenerate; the coefficient seam is covered by the pure-motor blend-endpoint checks |

What is lost: a fixture-level control that repeats a drift schedule with drift
coefficients equal to grip, and repeat agreement for Sparrow and Slidewinder
and for the sweeper drift (carried for Comet on the hairpin only). Round 1 of
this table also omitted the no-handbrake `DRIFT_CONTROL` cells and the
full-blend and repeat checks; review round 1 found that, and they are now
carried as above.

## Verification

All commands ran on the patched copy with `TMPDIR` and `XDG_*` under the job
directory and a unique project name. `HOME` was not changed.

Round 2, on `8f8eaf8` with the review round 1 changes (`--source-sha
8f8eaf8-qhandling`, `--timeout 900`):

- `ci.sh all`: PASS (doctor, import, validate with the tooling self-test at
  281 of 281 cases, test with 26 checks, exit-code proof), 712 s.
- `ci.sh labs --tier fast`: PASS, 113 labs, 282 s of lab time (342 s for the
  command), including `car_content_mapping` (0 s) and
  `calibration_hairpin_sustained` (6 s).
- Through `ci.sh labs --filter`, twice each: `car_content_mapping` fast PASS,
  PASS (0 s); `calibration_hairpin_sustained` fast PASS, PASS (7 s, 8 s);
  `wall_impact` extended PASS, PASS (1 s). `ci.sh labs --tier quarantine
  --list` parses and lists none of the four ids.
- `tools/car_content_lab/run_validation.py`: `CAR_CONTENT_LAB_PASS
  recipes=12 checks=496 negatives=9`.
- Race trace: `cosmetic_race_integration` run directly on an unmodified
  `8f8eaf8` copy and on the patched copy: 18 checks, 0 failed each, both
  `trace_sha256` `7b75e0fd271edea40fef56aa5ff4e4c9caf679400069434b4aa354c9185f3392`
  (logs `cosmetic-race-base-8f8eaf8.log` and
  `cosmetic-race-patched-8f8eaf8.log` in the job directory); through
  `ci.sh labs --tier extended --filter`: PASS (18 s). No `src/` file changed,
  so the longer race trace labs were not rerun in round 2.
- `calibration_hairpin_sustained` logs an intermittent "4 ObjectDB instances
  were leaked at exit" warning; `--verbose` names two `AudioStreamWAV` and two
  `AudioStreamPlaybackWAV` instances from DriveLab audio. It predates this
  change (the unmodified `0d73387` run and 11 of 30 round-1 runs show it) and
  the runner surfaces it without failing.
- Apart from that warning and the runner's own deliberate-error proof probe,
  the Godot logs of these runs have no `SCRIPT ERROR`, `Parse Error` or
  `ERROR:` lines.

Round 1, on `0d73387` (`--source-sha 0d73387-qhandling`):

- `ci.sh all`: PASS, 583 s. After the registry and document edits, one
  `ci.sh all` run failed one tooling self-test case (280 of 281: the macOS
  export of the suite's synthetic project logged `Condition "rename_error !=
  0"` around the signing and ZIP step); a direct `run_tests.sh` rerun failed
  that case and its dependent inventory-report case (279 of 281); the next
  `ci.sh all` passed (721 s). The case uses a synthetic project and the
  unchanged presets and tooling, and several other workers' Godot processes
  were running; the cause was not isolated. Round 2 passed 281 of 281.
- `ci.sh labs --tier fast`: PASS, 113 labs (114 with `wall_impact` still in
  `fast`). `wall_impact` through `--tier fast --filter`: PASS, then FAIL on
  `jolt-warning` with 1,407 checks and 0 failed; through `--tier extended`:
  PASS, PASS.
- Direct repeats: `wall_impact` 90 runs, `calibration_hairpin_sustained` 30
  runs, as reported above.
- Race traces through `ci.sh labs --tier extended --filter`: PASS for
  `cosmetic_race_integration`, `seeded_race`, `seeded_race_full_loop`,
  `jolt_eight_car` and `jolt_full_race`; the direct cosmetic trace on the
  patched copy was `7b75e0fd...f3392` (no base log was kept in round 1).

## Limits

- Lab and registry changes only; no handling, motor, recipe or fixture value
  changed, and no handling or feel claim is made.
- The wall rows were selected from a sweep on one pinned engine build and
  host. They pin exact witnesses; another Jolt build may need a re-sweep with
  `scenario_sweep.gd`.
- The hairpin probe now depends on the J39 controller, line, track, runner
  and car-setup files and pins J39's stock grip and drift selections; a change
  there can move its measurements.
- The no-handbrake controls cover the stock loadout, the nominal fixture
  start and one grip line per car and fixture. They detect a drift that
  starts without a handbrake tap on that line; they do not search for one.
  Standard assist stays on, so a brake tap while steering would also count
  as an entry and fail a control; none of the six controls issued one. Slip
  stayed at 0.0 degrees in every control, so they do not drive past the grip
  friction limit; they guard the drift-phase entry rules on the product
  tuning, as the retired controls did, not friction saturation.
- `wall_impact` stays off the per-push `fast` tier until R7 is resolved or
  accepted; its checks are deterministic, the warning is not.
- The deletion of `tools/handling_comparison/` is left to the coordinator.

## Integration and reviews

Integrated by the coordinator on main `8f8eaf8`; the round 2 diff was
rebased onto that commit by the worker.

Coordinator checks on a fresh `git archive 8f8eaf8` tree with the round 1
diff (before the rework) and the round 2 diff:
- Round 1: applied cleanly; the run was stopped when the review asked for
  changes.
- Round 2: registry `--list` across all tiers exit 0; `ci.sh labs --tier
  fast` PASS, 113 of 113 with the runner proof, 243 s;
  `car_content_mapping`, `calibration_hairpin_sustained` and
  `wall_impact` through `ci.sh labs` twice, both PASS (13 s each).
  `ci.sh all` was not rerun by the coordinator; the worker's round 2 run
  passed (self-test 281/281, 26 test checks), and the change touches no
  file under `src/`, `tests/` or `tools/ci/` other than `labs.list`.

Reviews (`review/implementation/quarantine-handling-{step,deepseek}-20261207.md`):
- DeepSeek round 1: no important findings; two reproducibility minors on
  the sweep tool, applied in round 2.
- StepFun round 1: one important finding, applied. Retiring
  `handling_comparison` dropped its no-handbrake spontaneous-drift controls
  on the product tuning; round 2 adds six such controls with forced-drift
  twins to `calibration_hairpin_sustained`. Five minors applied (narrow-row
  statement, consecutive-witness pulse scan, self-test counts, the
  `nose_cos` sweep convention, a retained base trace log).
- StepFun round 2 (scoped recheck): the important finding is resolved, the
  minors are resolved, and no new issue was found.

Coordinator decision: `tools/handling_comparison/` stays in the tree with
its retirement banner and no registry row, as a readable record of the
pre-J25 comparison; it is not run anywhere. R7 remains open and is
assigned to its own job.

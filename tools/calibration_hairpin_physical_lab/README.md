# Provisional M1.7 hairpin physical laboratory

This directory contains bounded, provisional physical diagnostics for the M1.2
HandlingLab `hairpin` bay. Both cases instantiate the committed
`scenes/laboratory/drive_lab.tscn`, install the car at the authored hairpin
start using the same public-field bridge as the sweeper lab, and execute real
committed 60 Hz physical ticks through the ordinary
`ArcadeMotor`/`AutomaticGearbox`/`MotorBodyAdapter` commit path.

- `hairpin_first_tick_probe.gd` / `.tscn` prove exactly one physical tick at the
  authored hairpin entry with initial forward speed 18 m/s, and check pose
  reconciliation, ground contact and the committed state.
- `hairpin_sustained_run_probe.gd` / `.tscn` drive the whole manoeuvre: a
  sustained drift line through the 180-degree corner and a matched grip line,
  each followed onto the authored exit straight, with per-tick telemetry. The
  same probe repeats the drift line for an exact repeat check and runs the
  no-handbrake controls for the three starters on the sweeper and hairpin bays.

Neither case is a turn, handling, lap-time, pace, fixture-performance, drift/grip
parity or M1.7 acceptance test. The handling comparison and the
capability-labelled motion/control review remain separate work.

## Files

| Path | Role |
| --- | --- |
| `hairpin_first_tick_probe.gd` / `.tscn` | committed one-tick first-tick diagnostic |
| `hairpin_sustained_run_probe.gd` / `.tscn` | sustained drift/grip physical run and measurement, drift repeat, no-handbrake controls |
| `failure_probe.gd` | deliberate failing-check control for the first-tick reporting path |
| `sustained_failure_probe.gd` | deliberate failing-check control for the sustained reporting path |
| `run_validation.sh` | isolated frozen-source runner, engine gate and output gate |

Helper logic lives under `tools/calibration_hairpin_path_lab/` and
`tools/grip_drift_comparison/`; those directories are read-only inputs here and
are never modified by this lab.

## Authored input

The physical cases use the committed authored hairpin bay and the provisional
18 m/s benchmark entry speed from `fixtures/handling/hairpin.json` and
`docs/BENCHMARKS.md` "Handling fixtures". The authored bay places the centerline
at world origin `(240, 0, 60)` with yaw 0. The conversion-only hairpin path
laboratory in `tools/calibration_hairpin_path_lab/` remains the owner of path
geometry and ordering semantics. The committed hairpin source refuses a
nearest-point route lookup because the exit leg runs back parallel to the
approach; the sustained case therefore tracks ordered progress by searching
only a bounded window around the previous station.

## Sustained case

The sustained case maps `content/cars/starter/comet.json`
(`car.balanced_starter`) through the committed `HandlingRecipeMapper` and
`RaceRecipeTuning.from_handling`, with the declared stock top speed as surge
cap, exactly as Practice does (`DriveLab.apply_selected_car`), and installs it
through `DriveLab.configure()`. Every projected motor field, including the J07
friction group (`lateral_grip`, `drift.rotation`, stability ceiling), is
asserted against the typed handling and the recipe; this lab tunes, scales or
substitutes no coefficient. The committed `DriftPhaseModel` and its laboratory
tuning remain the committed DriveLab ownership described in
`src/laboratory/drive_lab.gd`. No route qualification context is supplied, so
DriveLab grants no surge.

Two matched lines share one spawn pose, one ordered station stream and one
real 60 Hz tick loop:

- **drift**: the committed J39 drift controller
  (`tools/grip_drift_comparison/style_controller.gd` 1.0.0) on the authored
  centerline with the speed-profile parameter J39 selected for stock Comet on
  this hairpin (`a = 8.25 m/s^2`, usage 0;
  `docs/evidence/grip-drift-comparison-20261206.md`). It taps the handbrake
  with full steer into the turn 0.2 s before the corner, holds the nose 25
  degrees inside the travel direction while the drift model is in ENTRY or
  SUSTAINED, steers the line with throttle, and unwinds at the corner's exit
  heading.
- **grip**: the ordinary calibration follower only. No handbrake tap reaches
  the committed drift model, so it stays in `GRIP` with zero peak blend.

The drift line must also reach full drift influence (peak blend at least
0.99), and a second drift line in the same process must commit an identical
per-tick trace (`drift_repeat_agreement`).

## No-handbrake controls

The `no_handbrake_controls` case replaces the retired handling comparison's
`DRIFT_CONTROL` cells on the product tuning. For each starter (Comet, Sparrow,
Slidewinder) on the J39 sweeper and hairpin tracks in their DriveLab bays, the
car is installed by Practice's own `DriveLab.apply_selected_car` (checked equal
to the J39 car-setup projection) and driven by the committed J39 grip
controller at J39's stock grip selection (line usage 0.5; `a` from
`docs/evidence/grip-drift-comparison-20261206.md`) with no handbrake. The
control holds when the run reaches the authored finish clean (whole rotated
hull on the road, grounded every tick, no contact) and the drift model never
leaves `GRIP`: no entry event, no `ENTRY` or `SUSTAINED` tick, peak blend
exactly zero, final phase `GRIP`, no refusal.

Each control has a forced-drift twin: the same car and start driven by the
J39 drift controller at J39's stock drift selection (one handbrake tap, then a
held drift). The twin must enter on the handbrake, sustain at least 30 ticks
at full blend and recover to `GRIP`, and the control predicate must reject it,
so a control cannot pass by measuring nothing.

Until `e9729b2` the drift line used the handling comparison's slip schedule,
whose sustained speed setpoint was the drift lateral damping times the corner
radius (0.28 rad/s x 30 m = 8.4 m/s), and a tuning of 13 hand-copied motor
fields without the friction group. The J07 model
(`docs/evidence/m1-handling-model-decision-20261203.md`) removed the premise
that the travel direction turns at exactly the drift damping rate, and the
J25 recipes (`docs/evidence/wave3-j25-20261203.md`) raised Comet's drift
damping to 3.0 rad/s, so the setpoint became 90 m/s and the legacy tuning
held zero slip; the drift line left the road. The case now uses the product
tuning and the controller built for the J07 model
(`docs/evidence/quarantine-handling-20261206.md`).

Per committed tick the case records station, speed, forward speed, slip angle,
drift phase and phase name, drift blend, advisory stability factor, transition
event, yaw rate from the wrapped committed-heading delta, grounded flag, contact
and wall-contact flags, ground-support collider identity/role, lateral and
nearest path error, position, heading, command channels and gear index.

Reported measurements include the authored 18 m/s rolling start, corner-entry,
apex/minimum and corner-exit speeds, peak and median absolute sustained slip,
sustained useful-band fraction, drift-phase tick counts, contact/wall tick
counts, maximum lateral/nearest path error, whether the car stayed on the
road, whether grip was restored, and the drift-versus-grip elapsed-time and
speed deltas.

## What the first-tick probe checks

- the committed hairpin path builds and reports bay id `hairpin`;
- the ordinary committed DriveLab scene configures, settles, and makes no
  adapter calls before the case starts;
- the three committed hairpin collision and surface runs exist under
  `Bay_hairpin`;
- the authored spawn marker, installed pose, hull support height, and initial
  18 m/s forward speed are correct;
- the ground under the installed hull is the committed hairpin collider;
- one `CalibrationDriver` command is accepted at caller-ordered station 0.0;
- exactly one adapter step and one committed tick occur;
- the final state, body pose, telemetry, and post-tick ground remain valid.

## Deliberate failure probes

`failure_probe.gd` and `sustained_failure_probe.gd` are harness controls. Each
touches real committed identities (the hairpin path conversion and, for the
sustained control, the balanced-starter product coefficients), then records one
deliberate failing check so a green runner cannot hide a red check. Both are
expected to exit nonzero with `"pass":false`; the exit code is 3.

## Prerequisites

- Pinned Godot editor at
  `work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot`
  printing `4.7.2.stable.official.ed1daf0bf`.
- POSIX shell, `git`, `tar`, `lockf`, `mktemp`, `timeout`, and the shared
  coordinator lock.
- A git checkout containing `src/`, `scenes/`, `fixtures/`, `content/`,
  `project.godot`, and this directory.

## Run

From the repository root, freezing the declared input SHA:

```sh
candidate_sha=$(git rev-parse HEAD)
sh tools/calibration_hairpin_physical_lab/run_validation.sh \
  --source . \
  --sha "$candidate_sha" \
  --expect-sha "$candidate_sha" \
  --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --lock work/agents/coordinator/godot-test.lock \
  --timeout 120 \
  --log <job-dir>/calibration_hairpin_physical_lab.log
```

With `--log FILE`, the first-tick log is copied to `FILE` and the sustained log
to `FILE.sustained`, each bounded to 2 MiB.

Options: `--source DIR` (git checkout to freeze; default repository root),
`--sha SHA` (default `HEAD` of `--source`), `--expect-sha SHA` (refuse a
mismatch), `--godot BIN`, `--lock FILE`, `--timeout SECONDS` (per-call outer
bound, 1-120), `--log FILE`, `--keep-scratch`.

The runner extracts `git archive <sha>` into a private staging directory under
ignored `work/agents` (created if a plain checkout has no such directory yet,
rather than falling back to `${TMPDIR:-/tmp}`), overlays only
`tools/calibration_hairpin_physical_lab`, and stages private `HOME`, `TMPDIR`,
`XDG_CACHE_HOME`, `XDG_CONFIG_HOME` and `XDG_DATA_HOME`. It never imports the
live working tree and never writes the checkout's `.godot/` cache. Every engine
invocation is serialized on the coordinator lock and bounded by
`timeout -k 5`. The deliberate whole-run bound is at most 6 minutes.

Cancellation: `HUP`, `INT` and `TERM` stop and reap the engine call this run
owns, remove the staging directory and exit `143` instead of falling through
into the interrupted control flow. The supervising `timeout` process is a
direct child of the runner, so it is signalled and reaped by PID; the engine
PID recorded for the invocation is only signalled while it is still verified
to be this run's engine, and the record is cleared once the invocation is
reaped, so a recycled PID belonging to another process is never signalled.

Exit codes:

- `0`: both probe scenes reported `"pass":true` with `CHECKS_FAILED=0`, their
  exit codes were 0, and both deliberate failure probes exited nonzero with
  `"pass":false`;
- `1`: a probe check, output gate, or probe expectation failed;
- `2`: unsafe arguments, a SHA mismatch, an unusable or mismatched engine, or
  a frozen-source extraction failure.
- `143`: cancelled by `HUP`, `INT` or `TERM` after the owned engine call was
  reaped and the staging directory removed.

## Output contract

The first-tick probe prints one `M17_HAIRPIN_FIRST_TICK {...}` line and
`CHECKS_TOTAL=n CHECKS_FAILED=n`, then exits 0 when all checks pass. The
sustained probe prints one `M17_HAIRPIN_SUSTAINED_CASE {...}` line per case,
then one `M17_HAIRPIN_SUSTAINED_RUN {...}` summary carrying the full per-tick
traces, and finally `CHECKS_TOTAL=n CHECKS_FAILED=n`. The first failure probe
prints `CALIBRATION_HAIRPIN_PHYSICAL_FAILURE_PROBE {...}` with `"pass":false`
and exits 3; the sustained one prints
`CALIBRATION_HAIRPIN_PHYSICAL_SUSTAINED_FAILURE_PROBE {...}` with
`"pass":false` and exits 3. The runner gates `ERROR`, `SCRIPT ERROR`, `FATAL`,
`USER ERROR`, `Failed to load script`, and `Parse Error` lines in every log,
including successful runs.

## Limits

- Bounded local physical cases: one committed tick, the drift line (twice)
  and grip line at one stock car recipe, and the controls and twins at the
  three stock starters on two fixtures. No turn-quality, handling, grip/drift
  parity, lap-time, pace, fixture-performance or M1.7 acceptance claim.
- The 18 m/s profile is the authored rolling start; the drift line's speed
  follows the J39 controller's profile, and the grip line is the calibration
  follower at the authored 18 m/s, so the reported elapsed-time and speed
  deltas are not a grip-versus-drift pace comparison (J39 is).
- One pinned local engine; no cross-version or cross-host determinism claim.
- The private `_sample_bay` / spawn-field bridge and the ordered-station tracker
  are labelled provisional seams, not stable production APIs.
- No source or game files are modified by this lab.

# M1.3/M1.7 drafting laboratory

A pure, side-effect-free 60 Hz drafting evaluator plus a headless two-car
measurement on the authored 500 m straight. The model decides one follower
against one leader; the measurement drives two real `drive_lab.tscn` cars
through the real `MotorBodyAdapter` / `ArcadeMotor` path. This is an
integration-ready component and a measurement, not an M1.3/M1.7 acceptance
claim.

## Files

| Path | Role |
| --- | --- |
| `src/simulation/drafting_model.gd` | pure model: wake geometry, qualification, fade, drag reduction, validation |
| `tools/drafting_lab/drafting_lab_driver.gd` | pure-model checks, explicit fixtures, stock recipe mapping |
| `tools/drafting_lab/drafting_measurement.gd` | two real DriveLab cars, drag scale through the real motor, closing/overtake numbers |
| `tools/drafting_lab/validate_drafting_lab.gd` | headless `SceneTree` validator with one case per behavior |
| `tools/drafting_lab/run_validation.sh` | bounded isolated-copy wrapper (stages, imports, runs validator and failure proof) |

Helper scripts live only under `tools/drafting_lab/`; nothing here is placed
in `tests/`, so CI's test auto-discovery does not pick up lab helpers.

## Model contract

- `DraftingModel.propose(follower, leader, state, tuning, dt)` returns a
  `Proposal` or `null`. It never mutates any input; a refusal leaves the
  caller's prior `State` and `Tuning` untouched.
- `DraftingModel.evaluate_geometry(follower, leader, tuning)` is the pure
  geometry view. Invalid input returns a zero-valued dictionary with
  `eligible` false; it never throws.
- `State` is copyable and carries `eligible_time_s`, `active`, `fade_time_s`
  and the last `drag_reduction`. `Proposal` exposes `eligible`, `active`,
  `fading`, `drag_reduction`, `drag_scale`, telemetry and a transition `Event`
  (`QUALIFIED`, `FADE_STARTED`, `FADE_FINISHED`, `RESUMED`).

### Geometry

The leader's rear direction is the cone axis. For the follower position
relative to the leader:

- `gap_m` is the projection onto the leader's rear direction, positive when
  the follower is behind the leader;
- `lateral_m` is the projection onto the leader's right direction;
- `cone_angle_deg` is `atan2(|lateral_m|, gap_m)`.

Eligibility requires both cars grounded, `min_gap_m <= gap_m <= max_gap_m`,
`cone_angle_deg <= cone_deg` and `|lateral_m| <= lateral_separation_m`. The
defaults are the design values from docs/GAME_DESIGN.md:65-69 and the starter
car `handling.drafting` block: 5-20 m, +/-10 degrees, 1.5 m lateral
separation. The follower's own heading is deliberately not a gate; the design
specifies a position cone.

### Timing

Eligibility must hold continuously for `eligible_s` (0.7 s) before the full
reduction is granted. Leaving the wake before qualification resets the
accumulator. Losing eligibility after qualification starts a `fade_s` (0.5 s)
smooth decay; re-entering the wake during the fade cancels it and restores the
full reduction immediately. `active` means the full reduction applies now;
`fading` means the car is outside the wake but still inside the fade window.

### Drag reduction and stacking

`drag_reduction` is the actual fraction of drag removed, in
`[0, max_drag_reduction]`; `drag_scale` is `1 - drag_reduction`. The design
ceiling is 2% (`MAX_DRAG_REDUCTION_DESIGN`), so tuning may lower it but a
larger value is refused rather than clamped. The API accepts exactly one
leader, so two wakes cannot be summed; `Tuning.stackable = true` is refused.
Stacking is impossible by construction.

Every physical/timing value is a caller-supplied tuning field. The defaults
are the documented design values, not frozen product handling.

## Two-car measurement

`DraftingMeasurement.run()` instantiates two `scenes/laboratory/drive_lab.tscn`
cars, configures both with the same stock motor tuning (mapped from
`content/cars/starter/comet.json`) and the same adapter config, and places the
leader `gap_m` ahead of the follower with an optional lateral offset. Every
tick it evaluates the pure model from the committed `CarState` pair, applies
the returned `drag_scale` to a copy of the follower's motor tuning, and calls
each laboratory's real `step_once()` once. `ArcadeMotor.propose()` computes
drag purely from the caller-supplied tuning, so scaling the tuning's
`drag_aerodynamic` and `drag_rolling` is the equivalent committed seam: the
measurement is physical, not a model-only claim. `ArcadeMotor` itself is
unchanged.

The cars are put on collision layer 2 while keeping mask 1, so they see the
static world but not each other. The fixture measures the slipstream, not
car-car contact. Both cars keep the identical base tuning, so the drafting-off
run is the no-advantage control. The measured residual in that control is
float32 position rounding, about 0.06 mm over the straight.

Measured cases: initial gaps 4, 5, 10, 20 and 21 m, an outside-cone control
(10 m gap, 2.0 m lateral, outside both the cone and the lateral cap) and an
outside-lateral control (10 m gap, 1.6 m lateral, inside the cone but outside
the lateral cap). Each case runs drafting on and off. Reported numbers are
closing distance, end and maximum closing rate, overtake occurrence, projected
catch time/station, active-tick count and observed maximum reduction.

## Run

From the repository root:

```sh
tools/drafting_lab/run_validation.sh \
    --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
    --private-dir work/agents/<job-id>/private/drafting_lab_fresh \
    --log work/agents/<job-id>/logs/drafting-lab-run.log \
    --timeout 600
```

The default `--godot` path is the privately verified pinned executable above;
`--project` defaults to this checkout. The runner verifies the engine version
against `tools/toolchain/pin/engine.txt`, stages a private plain source copy
(excluding `.git`, `.godot`, `work`, `tools/ci/out` and Python caches),
redirects `HOME`/`TMPDIR`/XDG into the staging copy, bounds every Godot call
with `timeout -k 5`, serializes engine calls on
`work/agents/coordinator/godot-test.lock` with `/usr/bin/lockf`, gates engine
errors, and requires a `CHECKS_TOTAL` line with `CHECKS_FAILED=0`.

An explicit `--private-dir` is create-only and refused if it exists as a file,
directory, symlink or dangling symlink. Omit it for an auto-created private
copy under the repository's ignored `work` directory. `--case=<id>` selects
one validator case; `--case=intentional_failure` runs the deliberate failing
check.

Direct invocation from an isolated project copy also works after a headless
import:

```sh
godot --headless --fixed-fps 60 --path <isolated-project> \
    --script res://tools/drafting_lab/validate_drafting_lab.gd
```

## Failure proof and limits

The runner invokes `--case=intentional_failure` and fails unless that process
exits nonzero with `"pass":false`; the probe asserts that a 4 m follower (below
the 5 m window) qualifies for drafting, which must be false. This proves the
harness detects failures; a green run is not inferred from an exit code alone.

Honest limits: the pure cases consume scripted `CarState` records, not
integrated physics. The two-car measurement uses real DriveLab cars and the
real motor, but disables inter-car contact and runs only the flat 500 m
straight; it is not a race, traffic or contact test. The projected catch point
is a linear extrapolation of the final closing rate, not a simulated overtake.
The measurement does not establish that 2% is perceptible or choose a final
game magnitude. Multi-rival selection, cue presentation, AI/player use and
surface/airborne interaction are out of scope. Headless dummy display/audio
drivers; no platform, controller or gameplay claim and no M1.3/M1.7 acceptance
claim.

The design says drafting "cannot stack or exceed the normal maximum-speed
allowance" (`docs/GAME_DESIGN.md:67`). This lab enforces no stacking (the model
refuses `stackable = true`) and allows the drag reduction to raise the settled
terminal speed by about 1% inside the wake, which is the bounded terminal gain
the historical review proposed. The design text was not updated to match; the
interpretation is recorded here rather than silently assumed.

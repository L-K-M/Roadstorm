# J39 grip versus drift comparison laboratory

A headless laboratory for the M1.7 equal-entry, limit-seeking comparison of a
scripted grip controller and a scripted drift controller on the committed
handling fixtures. It measures; it does not tune. No `src/`, motor, car recipe
or fixture file is changed by running it, and it claims no M1 acceptance.
Results and their limits are recorded in
[`docs/evidence/grip-drift-comparison-20261206.md`](../../docs/evidence/grip-drift-comparison-20261206.md).

The older [`tools/handling_comparison/`](../handling_comparison/README.md) lab
is a first grip, drift, slip and surge measurement with scripted, non
limit-seeking schedules on the sweeper and hairpin only. This lab adds
limit-seeking controllers, the esses, the gravel corner, a mixed chain, the
maximum representable loadout and a Jolt/DriveLab cross-check.

## What runs

- **Fixtures.** `track_factory.gd` samples the authored segment lists of
  `fixtures/handling/{sweeper,hairpin,esses,gravel}.json` at 1 m, with each
  fixture's rolling entry speed (30, 18, 25 and 30 m/s). The esses fixture has
  no DriveLab bay, so it is driven on open flat ground far from every bay. The
  gravel fixture's 80 m sector uses the J07 section 6 provisional surface pair
  (`lateral_grip_multiplier` 0.85, `rolling_drag_add_m_s2` 0.4) through the
  committed `MotorTuning.for_surface`, blended linearly over a 2 m transition;
  the starter recipes declare no per-car surface modifier. Every track carries
  a 150 m lab-owned straight runoff after the authored finish for the exit and
  next-100 m records; elapsed time stops at the authored finish.
- **Mixed chain (exploratory proxy).** The four authored segment lists
  concatenated as sweeper, esses, gravel, hairpin (987.37 m, 30 m/s entry).
  In every order the four segment lists end away from their start, so no
  closed loop exists with exactly these segments; this is the only
  sweeper-first order whose path does not cross itself (closest non-adjacent
  approach 58.6 m). It is an open chain, not a lap, and not a committed
  fixture. It is searched like a fixture, so one line usage and one limit
  parameter per style must serve all five corners. **This leg is exploratory
  and is not part of the pass/fail judgement.** The lab applies the same
  criteria as on the fixtures (ten clean pairs, clean surge legs, Jolt clean
  status) and reports them in the `mixed_chain_exploratory` case as
  `observations` and `unmet`, and in the summary as `exploratory_observations`
  and `exploratory_unmet`; they never change `checks`, `failed` or the exit
  code. The chain's delta is computed over its clean pairs only. The
  M1.7 mixed-loop requirement of ten clean pairs is not met by this lab (see
  the evidence document).
- **Cars.** The three starters at stock (Practice/DriveLab mapping:
  `HandlingRecipeMapper` then `RaceRecipeTuning.from_handling`, surge cap at
  the declared top speed) and at the maximum representable loadout, Engine 2 /
  Tires 2 / Chassis 0, through the committed `GarageLoadout.apply_to_motor`.
  The committed rules refuse Chassis, and the refusal is recorded. The drift
  phase tuning is the DriveLab laboratory tuning with the recovery blend taken
  from `drift_exit_blend_time_s`, as `RaceSimulation` does.
- **Line family.** Shared by both styles. `limit_line.gd` builds a lateral
  offset line by projected minimum-curvature relaxation inside
  `usage * (half width - 1.2 m)`; usage 0 is the centerline. The line reads no
  car coefficient.
- **Controllers** (`style_controller.gd`, version 1.0.0; lab 1.1.0). Both use the
  committed `CalibrationDriver` pursuit on the line for ordinary steering and
  one speed law tracking a profile `v = sqrt(a / |kappa|)` with a fixed
  7.5 m/s^2 braking envelope (below every starter's authored braking).
  - Grip: pursuit steering, throttle and brake track the profile.
  - Drift: grip driving between corners. A one-tick handbrake tap with full
    steer into the turn fires 0.2 s before the authored corner entry. While the
    drift model is in ENTRY or SUSTAINED, steering holds the nose 25 degrees
    inside the travel direction (plus a bounded pursuit correction) and never
    drops below |steer| 0.22, so a held drift is never read as an unwind.
    Throttle steers the line around the profile (more when wide, less when
    tight). When the nose reaches the corner's exit heading the controller
    unwinds below the 0.2 unwind threshold; the rest of that corner is driven
    in grip without the drift profile cap.
  Neither controller reads a car coefficient object.
- **Search.** One bounded search per style, car, loadout and track, with an
  identical schedule: for each line usage in {0, 0.5, 0.9}, a coarse grid of
  the limit parameter `a` in {5, 6, 7, 8, 9, 10, 11, 12, 14, 16, 18, 21, 25}
  m/s^2, then two refinement pairs (plus and minus 0.5, then 0.25) around the
  best acceptable candidate: 51 runs per style. A candidate is acceptable when
  it is clean with at least 0.3 m of whole-hull road margin. The fastest
  acceptable candidate is selected, so the result is bounded by this
  controller, this search and the margin rule. Neither style is slowed
  deliberately.
- **Paired runs.** Ten pairs at the selected parameters. Pair `k` applies the
  same entry perturbation to both styles (lateral 0/plus or minus 0.15-0.25 m,
  heading 0/plus or minus 0.25-0.5 degrees, speed 0/plus or minus
  0.15-0.3 m/s; pair 0 is the nominal fixture entry). When a style's selected
  candidate is not clean on every pair, that style falls back to its next
  ranked search candidate (acceptable ones by elapsed time, then clean ones
  without the margin), at most four times, under the same rule for both
  styles. Each cell records its fallbacks.
- **Clean.** Finished, finite, no controller/motor refusal, no wall or car
  contact, no spin (|slip| above 65 degrees while drifting) and the whole
  rotated hull (1.8 x 3.8 m) on the road surface at every tick up to 50 m past
  the finish. A drift run must also enter, sustain at least 30 ticks and
  recover in every corner. No run uses a reset.
- **Slip band.** Per drift corner over SUSTAINED ticks: minimum, median and
  maximum |slip| and the in-band fraction. The band is held when every clean
  drift run has at least 30 sustained ticks and a median |slip| inside 12-40
  degrees in every corner.
- **Surge.** The drift style repeats its ten runs with the DriveLab surge
  episode at 0, 0.5, 1.0 and 1.5 m/s (0.5 s ramp, 2 s cooldown), triggered on
  the clean steering-unwind exit. The lab records speed 0.5/1/2 s after the
  last drift exit, the time over the next 100 m of travel, the fixture elapsed
  time and the delta against grip. `SurgePolicy` qualification is evaluated
  alongside as a shadow verdict in two slip-sign conventions.
- **Paths.** The matrix runs on a lab-owned world-frame integration of the
  committed pure kernels (`DriftPhaseModel.propose`, the surge curve,
  `MotorTuning.for_surface`, `ArcadeMotor.propose`). Full mode repeats every
  paired run on the committed `DriveLab` scene (Jolt `CharacterBody3D` and
  `MotorBodyAdapter`) and requires the same clean status and an elapsed time
  within one tick. The route-local `RaceSimulation` kinematic backend is
  probed separately: on the committed Riviera slice a zero-steer car follows
  every bend, so corner fixtures cannot be compared on it.
- **DriveLab qualification probe.** One DriveLab drift with a route-supplied
  qualification context (`controlled_surge_test` off): the case requires
  DriveLab's own `SurgePolicy` to grant the clean in-band drift exactly as the
  nose-rotation-positive shadow verdict does. `tests/handling/
  drive_lab_surge_qualification.gd` is the focused regression for the slip
  sign that `DriveLab._surge_sample` passes to `SurgePolicy`.
- **Scratch candidates** (`--proposals`). Drift-only coefficient candidates on
  in-memory `MotorTuning` copies of the stock cars, each with a fresh drift
  search and ten runs against the unchanged stock grip pairs. A check requires
  each candidate's grip run on all ten paired entries to have the same
  SHA-256 trace digest (per-tick position, heading, speed, station, drift
  phase and slip) as the stock grip run. Mixed-chain candidate rows are
  recorded in a separate exploratory case.

## Commands

From a private project copy (the lab writes nothing into the checkout):

```sh
godot --headless --fixed-fps 60 --path <project> \
  --script res://tools/grip_drift_comparison/validate_grip_drift.gd \
  -- --mode=quick
godot --headless --fixed-fps 60 --path <project> \
  --script res://tools/grip_drift_comparison/validate_grip_drift.gd \
  -- --mode=full --proposals --summary-out=<job>/grip_drift_full.json
godot --headless --fixed-fps 60 --path <project> \
  --script res://tools/grip_drift_comparison/validate_grip_drift.gd \
  -- --intentional-failure
```

Options: `--mode=quick|full`, `--proposals` (full mode only), `--no-jolt`
(skip the DriveLab cross-check), `--summary-out=<path>`,
`--intentional-failure`. Quick mode (Comet stock, sweeper, motor path, search
budget 18 per style, three pairs) takes a few seconds; it is what
`tests/handling/grip_drift_quick.gd` runs in CI; it also launches the
intentional-failure path as a standalone child process and requires exit 1. Full mode with `--proposals` took about 17 minutes
on the measurement host.

Point `TMPDIR` and the XDG directories at private scratch and give the copy a
unique `application/config/name` so `user://` does not collide; the lab itself
writes only the optional summary file.

## Output and exit codes

One `GRIP_DRIFT_CASE {...}` line per case, one `GRIP_DRIFT_CELL {...}` line per
comparison cell and a final
`GRIP_DRIFT_SUMMARY {"checks":N,"failed":M,"pass":...,"mode":...,"cases":K,
"exploratory_observations":X,"exploratory_unmet":Y}`. Exploratory cases print
`"exploratory":true,"in_pass_fail":false` with `observations` and `unmet`.
Exit 0 when every check passed, 1 otherwise; `--intentional-failure` always
exits 1 with one deliberate failure. The summary file holds every search
candidate, the paired-run aggregates, surge legs, Jolt comparison, probes and
the aims table.

## Files

| File | Role |
| --- | --- |
| `validate_grip_drift.gd` | SceneTree entry point |
| `grip_drift_lab.gd` | orchestration, search, pairs, cases, summary |
| `track_factory.gd` | fixture contracts to tracks, mixed chain, DriveLab origins |
| `fixture_track.gd` | sampled geometry, corners, surfaces, ordered projection |
| `limit_line.gd` | shared line family and speed profile |
| `style_controller.gd` | grip and drift controllers |
| `fixture_runner.gd` | motor and DriveLab/Jolt run loops and measurement |
| `car_setup.gd` | stock and maximum loadout tunings, drift tuning, surface table |

## Limits

- One pinned engine and host. Same-host determinism only.
- The controllers are laboratory scaffolding. The search is bounded; a
  different line family or controller could be faster for either style.
- The esses and mixed chain have no DriveLab bay and no road collider; the
  DriveLab flat-ground contract carries `grounded` without a support query, so
  the Jolt cross-check there exercises the body sweep and commit only.
- No surface handling exists in any production backend yet
  (`MotorTuning.for_surface` has no `src/` caller); the gravel numbers use the
  J07 provisional table applied by this lab as the coordinator.
- No human play, controller or physical pad was used.
